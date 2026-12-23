import Foundation

struct PadError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Tool: String, Codable, CaseIterable {
    case select, pen, line, arrow, rectangle, text
    var isSegment: Bool { self == .line || self == .arrow }
    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .pen: return "pencil.tip"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .text: return "textformat"
        }
    }
    var title: String {
        switch self {
        case .select: return "選択"
        case .pen: return "ペン"
        case .line: return "直線"
        case .arrow: return "矢印"
        case .rectangle: return "四角"
        case .text: return "文字"
        }
    }
    var key: String {
        switch self {
        case .select: return "v"
        case .pen: return "p"
        case .line: return "l"
        case .arrow: return "a"
        case .rectangle: return "r"
        case .text: return "t"
        }
    }
}

struct Mark: Codable, Equatable, Identifiable {
    var id = UUID()
    var tool: Tool
    var color: String
    var width: CGFloat
    var points: [CGPoint]
    var text = ""
    // Absent on existing boards. Rotation is clockwise in the image's y-down space.
    var rotationDegrees: CGFloat?
    var stretch: CGSize?
    // Signed midpoint offset in units of the arrow's end-to-end length.
    // A straight arrow keeps the original two points and omits this field.
    var bend: CGFloat?
}

struct Peer: Codable, Identifiable, Equatable {
    let id: UUID
    let pid: Int32
    let name: String
    var supportsSwitch: Bool?
    var serverVersion: String?
    var application: AgentApp?
    var supportsAccess: Bool?
    var label: String { application?.title ?? (supportsAccess == true ? "未確認のアプリ" : name) }
}

struct Request: Codable, Identifiable, Equatable {
    var id = UUID()
    let peer: Peer
    let boardID: UUID
    let revision: Int
    let original: Bool
    var created = Date()
    var revoked = false
    var fetched = false
    var resultID: String?
    var opened = false
    // Pulled images are delivered only to the originating call. Snapshots stay
    // available locally for comparison and a single reply.
    var accessID: UUID?
    var label: String { String(id.uuidString.prefix(6)) }
    var status: String {
        if revoked { return "解除済み" }
        if resultID != nil { return opened ? "確認済み" : "返答あり" }
        return fetched ? "取得済み" : "共有中"
    }
}

extension URL {
    func child(_ name: String) -> URL { appendingPathComponent(name) }
    func load<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: self))
    }
    func save<T: Encodable>(_ value: T) throws {
        try JSONEncoder().encode(value).write(to: self, options: .atomic)
    }
}

struct Store {
    let root: URL
    var history: URL { root.child("recent.json") }
    var assets: URL { root.child("assets") }
    var peers: URL { root.child("peers") }
    var shares: URL { root.child("shares") }
    private var mcpSetting: URL { root.child("mcp-enabled.json") }
    var mcpEnabled: Bool { (try? mcpSetting.load(Bool.self)) == true }
    func folder(_ id: UUID) -> URL { shares.child(id.uuidString) }
    func asset(_ id: UUID) -> URL { assets.child(id.uuidString + ".png") }

    init(root: URL? = nil) throws {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory,
            in: .userDomainMask)[0].child("DirectorPad")
        for dir in [self.root, peers, shares, assets, accessQueue] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
        }
        try locked {
            if !FileManager.default.fileExists(atPath:mcpSetting.path) {
                // Keep an outstanding request from the previous version available.
                try mcpSetting.save(requests().contains { !$0.revoked })
            }
        }
    }

    // Serialize share publication, revocation, reads and replies across the app and stdio processes.
    func locked<T>(_ body: () throws -> T) throws -> T {
        try exclusive("lock",body)
    }

    // Drawing should not wait for an AI client decoding a large result image.
    // Deletion takes the history lock first, then the MCP lock.
    func historyLocked<T>(_ body: () throws -> T) throws -> T {
        try exclusive("history.lock",body)
    }

    private func exclusive<T>(_ name: String, _ body: () throws -> T) throws -> T {
        let fd = open(root.child(name).path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw PadError("保存領域を開けません。") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw PadError("保存中です。再試行してください。") }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }

    func connections() throws -> [Peer] {
        guard mcpEnabled else { return [] }
        return try FileManager.default.contentsOfDirectory(at: peers, includingPropertiesForKeys: nil)
            .compactMap { try? $0.load(Peer.self) }
            .filter { $0.supportsSwitch == true && $0.pid > 0 && kill($0.pid, 0) == 0 }
            .sorted { ($0.label,$0.id.uuidString) < ($1.label,$1.id.uuidString) }
    }

    func requireMCP() throws {
        guard !hasPendingRemoval else {
            throw PadError("保存データの削除が完了していません。DirectorPad で保存先を確認してください。")
        }
        guard mcpEnabled else {
            throw PadError("DirectorPad の「AI 接続」で MCP をオンにしてください。")
        }
    }

    func setMCPEnabled(_ enabled: Bool) throws {
        try locked {
            guard enabled != mcpEnabled else { return }
            // Close access before touching individual requests. If interrupted, finish
            // revoking the previous session before the next enable can grant access.
            if !enabled { try mcpSetting.save(false) }
            defer { signalRequestChange() }
            try clearAccessQueue()
            try resetAllowedApps()
            for var request in try requests() where !request.revoked {
                request.revoked = true
                try folder(request.id).child("request.json").save(request)
            }
            if enabled { try mcpSetting.save(true) }
        }
    }

    func requests() throws -> [Request] {
        try FileManager.default.contentsOfDirectory(at: shares, includingPropertiesForKeys: nil)
            .compactMap { dir -> Request? in
                guard let id = UUID(uuidString:dir.lastPathComponent),
                      let request = try? dir.child("request.json").load(Request.self),
                      request.id == id else { return nil }
                return request
            }
            .sorted { $0.created > $1.created }
    }

    func publish(_ board: Board, png: Data, peer: Peer, original: Bool) throws -> Request {
        try locked {
            try makeSnapshot(board,png:png,peer:peer,original:original)
        }
    }

    // The history lock is acquired first by the editor. Call under the MCP lock.
    func makeSnapshot(_ board: Board, png: Data, peer: Peer, original: Bool, accessID: UUID? = nil) throws -> Request {
        try requireMCP()
        guard try connections().contains(peer) else { throw PadError("接続が終了しました。再接続してください。") }
        let request = Request(peer: peer, boardID: board.id, revision: board.revision, original: original, accessID: accessID)
        let dir = folder(request.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        do {
            try dir.child("board.json").save(board.sharingSnapshot)
            try png.write(to: dir.child("marked.png"), options: .atomic)
            try dir.child("request.json").save(request)
            signalRequestChange()
            return request
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    func update<T>(_ id: UUID, for peer: Peer? = nil, _ change: (inout Request, URL) throws -> T) throws -> T {
        try locked {
            if peer != nil { try requireMCP() }
            let dir = folder(id)
            let file = dir.child("request.json")
            guard var request = try? file.load(Request.self), request.id == id,
                  peer == nil || (!request.revoked && request.peer == peer) else {
                throw PadError("共有中の依頼が見つかりません。")
            }
            let before = request
            let result = try change(&request, dir)
            if request != before {
                try file.save(request)
                signalRequestChange()
            }
            return result
        }
    }
}
