import Foundation

// Marks belong to this occurrence of an image, in original pixels from its top left.
struct ImagePlacement: Equatable, Identifiable {
    let id: String
    let asset: UUID
    let width: Int
    let height: Int
    var marks: [Mark]
}

struct Board: Equatable, Identifiable {
    let id: UUID
    private(set) var placement: ImagePlacement
    var revision: Int
    var note: String
    let sourceRequest: UUID?
    // Older work has no reliable creation time. Opening or moving it is not an edit.
    private(set) var createdAt: Date?
    private(set) var updatedAt: Date?

    // Single-image editor. The original occupies the whole canvas at 1:1.
    var width: Int { placement.width }
    var height: Int { placement.height }
    var size: CGSize { CGSize(width:width,height:height) }
    var marks: [Mark] {
        get { placement.marks }
        set { placement.marks = newValue }
    }
    var referencedAssets: Set<UUID> { [placement.asset] }

    // A template and its copies never share editing or request identities.
    func duplicate(asset: UUID) -> Board {
        let copies = marks.map { mark -> Mark in
            var copy = mark
            copy.id = UUID()
            return copy
        }
        return Board(asset:asset,width:width,height:height,marks:copies,note:note)
    }

    mutating func advanceRevision() {
        if revision < Int.max { revision += 1 }
        updatedAt = Date()
    }

    var sharingSnapshot: Board {
        var copy = self
        copy.createdAt = nil
        copy.updatedAt = nil
        return copy
    }

    func validate() throws {
        guard Raster.validDimensions(width,height),
              revision >= 0, revision < Int.max,
              Set(marks.map(\.id)).count == marks.count,
              marks.allSatisfy(\.validForDrawing) else {
            throw PadError("画像サイズまたは注釈のデータが正しくありません。")
        }
    }

    init(id: UUID = UUID(), asset: UUID = UUID(), width: Int, height: Int,
         revision: Int = 0, marks: [Mark] = [], note: String = "", sourceRequest: UUID? = nil) {
        self.id = id
        // v1 has one implicit placement. Reconstruct the same ID for history and every snapshot.
        placement = ImagePlacement(id:"image-" + id.uuidString,asset:asset,width:width,height:height,marks:marks)
        self.revision = revision
        self.note = note
        self.sourceRequest = sourceRequest
        createdAt = Date()
        updatedAt = createdAt
    }
}

// Disk format shared by recent.json and shares/<request>/board.json.
// Keep the v1 keys independent of the editor's object structure.
private struct BoardV1: Codable {
    let schemaVersion: Int
    let id: UUID
    let asset: UUID
    let width: Int
    let height: Int
    let revision: Int
    let marks: [Mark]
    let note: String
    let sourceRequest: UUID?
    let createdAt: Date?
    let updatedAt: Date?
}

extension Board: Codable {
    private enum Header: String, CodingKey { case schemaVersion }

    init(from decoder: Decoder) throws {
        let header = try decoder.container(keyedBy:Header.self)
        let version = try header.decode(Int.self,forKey:.schemaVersion)
        switch version {
        case 1:
            let data = try BoardV1(from:decoder)
            self.init(id:data.id,asset:data.asset,width:data.width,height:data.height,
                      revision:data.revision,marks:data.marks,note:data.note,sourceRequest:data.sourceRequest)
            createdAt = data.createdAt
            updatedAt = data.updatedAt
            try validate()
        default:
            throw UnsupportedBoardVersion(version:version)
        }
    }

    func encode(to encoder: Encoder) throws {
        try validate()
        try BoardV1(schemaVersion:1,id:id,asset:placement.asset,width:width,height:height,
                    revision:revision,marks:marks,note:note,sourceRequest:sourceRequest,
                    createdAt:createdAt,updatedAt:updatedAt).encode(to:encoder)
    }
}

struct UnsupportedBoardVersion: LocalizedError {
    let version: Int
    var errorDescription: String? { "保存形式 \(version) に対応するバージョンのDirectorPadで開いてください。" }
}
