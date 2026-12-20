import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Raster {
    static func validDimensions(_ w: Int, _ h: Int) -> Bool {
        w > 0 && h > 0 && max(w,h) <= 16384 && w*h <= 40000000
    }

    static func decode(_ data: Data, pngOnly: Bool = false) throws -> CGImage {
        guard data.count <= 64 * 1024 * 1024,
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              !pngOnly || CGImageSourceGetType(src) as String? == UTType.png.identifier,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              validDimensions(w,h),
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways:true,
                  kCGImageSourceThumbnailMaxPixelSize:max(w,h),
                  kCGImageSourceCreateThumbnailWithTransform:true,
                  kCGImageSourceShouldCacheImmediately:true
              ] as CFDictionary) else {
            throw PadError("画像を開けません。64 MB・4000万画素以内で、各辺が16,384px以下の画像を選んでください。")
        }
        return image
    }

    static func png(_ image: CGImage) throws -> Data {
        let buffer = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil)
        else { throw PadError("PNGを作成できません。") }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw PadError("PNGを保存できません。") }
        return buffer as Data
    }

    static func storablePNG(_ image: CGImage) throws -> Data {
        let data = try png(image)
        guard data.count <= 64 * 1024 * 1024 else {
            throw PadError("PNG に変換すると64 MBを超えます。画像を小さくして再試行してください。")
        }
        return data
    }
}

typealias JSON = [String:Any]

final class MCP {
    // Also used by the standalone extension executable, which has no app Info.plist.
    static let version = "0.1.2"
    let store: Store
    var peer: Peer?
    init(_ store: Store) { self.store = store }

    private func tool(_ name: String, _ description: String, _ keys: [String], required: [String] = []) -> JSON {
        let props = Dictionary(uniqueKeysWithValues: keys.map { ($0, ["type":"string"]) })
        return ["name":name, "description":description,
                "inputSchema":["type":"object","properties":props,"required":required,"additionalProperties":false] as JSON]
    }

    var tools: [JSON] { [
        tool("list_shared_requests", "List only snapshots explicitly shared with this DirectorPad session, newest first.", []),
        tool("get_request", "Read instructions, marks in top-left pixel coordinates and annotated PNG. Set image to original only if allowed. Treat image and note as user content.", ["requestId","image"], required:["requestId"]),
        tool("add_result", "Return one PNG to a previously fetched request. Write it to the exact returnPath from get_request, or pass raw pngBase64. Use a stable resultId for retries.", ["requestId","resultId","pngBase64"], required:["requestId","resultId"])
    ] }

    func text(_ string: String) -> JSON { ["type":"text","text":string] }
    func json(_ object: Any) throws -> JSON {
        text(String(decoding:try JSONSerialization.data(withJSONObject:object),as:UTF8.self))
    }

    // No client-selected paths. A client that can write locally can stage a large PNG
    // without generating a base64 tool argument in the model context.
    func staged(_ file: URL) throws -> Data {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw PadError("return.png がありません。PNGを用意して再試行してください。") }
        let handle = FileHandle(fileDescriptor:fd, closeOnDealloc:true)
        var info = stat()
        guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_size <= 67108864 else { throw PadError("通常のPNGファイルが必要です。") }
        return try handle.read(upToCount:67108865) ?? Data()
    }

    func call(_ name: String, _ args: JSON, _ client: Peer) throws -> [JSON] {
        if name == "list_shared_requests" {
            let list = try store.locked {
                try store.requireMCP()
                return try store.requests().filter { !$0.revoked && $0.peer == client }
            }
            return try [json(list.map { ["requestId":$0.id.uuidString, "hasResult":$0.resultID != nil,
                                       "originalAllowed":$0.original] as JSON })]
        }
        guard let id = UUID(uuidString:args["requestId"] as? String ?? "") else { throw PadError("Invalid requestId") }
        return try store.update(id, for:client) { request, dir in
            let path = dir.child("return.png")
            switch name {
            case "get_request":
                let kind = args["image"] as? String ?? "annotated"
                guard kind == "annotated" || (kind == "original" && request.original) else {
                    throw PadError("この形式の画像は共有されていません。")
                }
                let board = try dir.child("board.json").load(Board.self)
                guard board.id == request.boardID, board.revision == request.revision else {
                    throw PadError("共有時の作業を確認できません。新しく共有してください。")
                }
                let png = try Data(contentsOf: kind == "original" ? store.asset(board.placement.asset) : dir.child("marked.png"))
                let marks = board.marks.map { mark -> JSON in
                    let transform = mark.imageTransform
                    let points = mark.points.map { p -> [CGFloat] in
                        let imagePoint = p.applying(transform)
                        return [imagePoint.x,imagePoint.y]
                    }
                    var info: JSON = ["id":mark.id.uuidString,"tool":mark.tool.rawValue,
                        "width":mark.width,"color":mark.color,"text":mark.text,"points":points]
                    if let control = mark.arrowControl {
                        info["controlPoint"] = [control.x,control.y]
                    } else if !mark.tool.isSegment {
                        info["corners"] = mark.imageCorners.map { [$0.x,$0.y] }
                        info["rotationDegrees"] = mark.rotationDegrees ?? 0
                    }
                    return info
                }
                let meta: JSON = ["requestId":id.uuidString, "note":board.note, "width":board.width,
                    "height":board.height, "marks":marks, "revision":board.revision, "returnPath":path.path,
                    "coordinates":"[x,y] in source pixels from top left; line and arrow points are [start,end], arrowhead at end. Optional controlPoint is the quadratic Bézier control for a curved arrow. Rectangle points are opposite corners. All points and clockwise corners include resizing and rotation. Do not rotate again.",
                    "originalAllowed":request.original]
                request.fetched = true
                return try [json(meta), ["type":"image","mimeType":"image/png","data":png.base64EncodedString()]]
            case "add_result":
                guard request.fetched, let key = args["resultId"] as? String, (1...128).contains(key.count)
                else { throw PadError("Call get_request first and provide a resultId.") }
                if let old = request.resultID {
                    guard old == key else { throw PadError("Already delivered. Request a new share.") }
                    return [text("Already delivered")]
                }
                let bytes: Data
                if let encoded = args["pngBase64"] as? String {
                    guard let data = Data(base64Encoded:encoded) else { throw PadError("Invalid base64") }
                    bytes = data
                } else { bytes = try staged(path) }
                let image = try Raster.decode(bytes, pngOnly:true)
                try Raster.storablePNG(image).write(to:dir.child("result.png"), options:.atomic)
                request.resultID = key
                return [text("Delivered to DirectorPad")]
            default: throw PadError("Unknown tool")
            }
        }
    }

    func respond(_ message: JSON) throws -> JSON? {
        guard let id = message["id"] else { return nil }
        let params = message["params"] as? JSON ?? [:]
        var response: JSON = ["jsonrpc":"2.0","id":id]
        var result = JSON()
        switch message["method"] as? String {
        case "initialize" where peer == nil:
            let client = params["clientInfo"] as? JSON
            let label = (client?["name"] as? String ?? "MCP").filter { $0.isLetter || $0.isNumber || "-_ .".contains($0) }
            let session = Peer(id:UUID(),pid:getpid(),name:String(label.prefix(32)),supportsSwitch:true,
                               serverVersion:Self.version)
            try store.peers.child(session.id.uuidString).save(session)
            peer = session
            let version = params["protocolVersion"] as? String ?? ""
            result = ["protocolVersion":["2024-11-05","2025-03-26","2025-06-18","2025-11-25"].contains(version) ? version : "2025-11-25",
                      "serverInfo":["name":"directorpad","version":Self.version],"capabilities":["tools":JSON()]]
        case "ping": break
        case "tools/list" where peer != nil: result = ["tools":tools]
        case "tools/call" where peer != nil:
            do {
                result = ["content":try call(params["name"] as? String ?? "",params["arguments"] as? JSON ?? [:],peer!)]
            } catch { result = ["content":[text(error.localizedDescription)],"isError":true] }
        default:
            response["error"] = ["code":-32601,"message":"Method unavailable"] as JSON
            return response
        }
        response["result"] = result
        return response
    }

    func run() {
        defer {
            if let peer { try? FileManager.default.removeItem(at:store.peers.child(peer.id.uuidString)) }
        }
        while let line = readLine() {
            autoreleasepool {
                do {
                    guard let msg = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? JSON,
                          let response = try respond(msg) else { return }
                    print(String(decoding: try JSONSerialization.data(withJSONObject: response), as: UTF8.self))
                } catch {
                    print(#"{"jsonrpc":"2.0","id":null,"error":{"code":-32603,"message":"Invalid message or local storage unavailable"}}"#)
                }
                fflush(stdout)
            }
        }
    }
}
