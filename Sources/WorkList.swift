import Foundation

// Keep recent.json a flat array of v1 boards. The array itself is the user's
// order. Only a local checkpoint needs to name the board open in the editor.
struct WorkList: Codable {
    let items: [Board]
    let activeID: UUID?

    init(_ items: [Board], activeID: UUID? = nil) {
        self.items = items
        self.activeID = activeID ?? items.first?.id
    }

    private struct Row: Codable {
        let board: Board
        let isCurrent: Bool
        private enum Keys: String, CodingKey { case isCurrent }

        init(_ board: Board, current: Bool) {
            self.board = board
            isCurrent = current
        }

        init(from decoder: Decoder) throws {
            board = try Board(from:decoder)
            let container = try decoder.container(keyedBy:Keys.self)
            isCurrent = try container.decodeIfPresent(Bool.self,forKey:.isCurrent) ?? false
        }

        func encode(to encoder: Encoder) throws {
            try board.encode(to:encoder)
            if isCurrent {
                var container = encoder.container(keyedBy:Keys.self)
                try container.encode(true,forKey:.isCurrent)
            }
        }
    }

    init(from decoder: Decoder) throws {
        let rows = try [Row](from:decoder)
        let ids = Set(rows.map(\.board.id))
        guard ids.count == rows.count else { throw PadError("作業一覧に同じ ID が重複しています。") }
        let current = rows.filter(\.isCurrent)
        guard current.count <= 1 else { throw PadError("編集中の画像を特定できません。") }
        // Before manual ordering the first row was always the open board.
        self.init(rows.map(\.board),activeID:current.first?.board.id)
    }

    func encode(to encoder: Encoder) throws {
        let ids = Set(items.map(\.id))
        guard ids.count == items.count, activeID.map(ids.contains) ?? items.isEmpty else { throw HistoryConflict() }
        var container = encoder.unkeyedContainer()
        for item in items {
            try container.encode(Row(item,current:item.id == activeID))
        }
    }
}

// The gap is expressed in the order visible at mouse-down. Removing the
// selected rows shifts that gap by the number of selected rows above it.
struct WorkMove {
    let order: [UUID]
    let moving: Set<UUID>

    func destination(at gap: Int) -> [UUID]? {
        guard (0...order.count).contains(gap), !moving.isEmpty else { return nil }
        let block = order.filter(moving.contains)
        guard block.count == moving.count else { return nil }
        let before = order.prefix(gap).filter { !moving.contains($0) }
        let after = order.dropFirst(gap).filter { !moving.contains($0) }
        return before + block + after
    }
}

extension Pad {
    func moveWork(_ move: WorkMove, to gap: Int) throws {
        textField?.finish()
        guard recent.map(\.id) == move.order, let next = move.destination(at:gap) else {
            throw HistoryConflict()
        }
        guard next != move.order else { return }
        remember(.order(try restoreOrder(next)))
    }

    // A list move never reopens the canvas or rewrites the board's revision.
    // Persist first so a failed write leaves both list and undo stack intact.
    func restoreOrder(_ order: [UUID]) throws -> [UUID] {
        try flushChanges()
        let previous = recent.map(\.id)
        guard order.count == previous.count, Set(order) == Set(previous) else { throw HistoryConflict() }
        let byID = Dictionary(uniqueKeysWithValues:recent.map { ($0.id,$0) })
        let updated = order.compactMap { byID[$0] }
        try historyStorage.select(WorkList(updated,activeID:board?.id))
        maintenanceIssue = historyStorage.maintenanceIssue
        recent = updated
        return previous
    }
}
