import AppKit

enum HistoryRemoval {
    case selected(Set<UUID>)
    case all

    static func one(_ id: UUID) -> Self { .selected([id]) }
}

// A small journal lets us retry interrupted cleanup without retaining another copy of the images.
private struct RemovalPlan: Codable {
    let boards: Set<UUID>
    let assets: Set<UUID>
    let requests: Set<UUID>
}

extension Store {
    private var pendingRemoval: URL { root.child("pending-removal.json") }
    var hasPendingRemoval: Bool { FileManager.default.fileExists(atPath:pendingRemoval.path) }

    private func checkFolders() throws {
        for url in [root,assets,shares] {
            let info = try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey])
            guard info.isDirectory == true, info.isSymbolicLink != true else {
                throw PadError("保存先のフォルダを確認できないため、削除を中止しました。")
            }
        }
    }

    // Call under the same lock as MCP fetches and replies. Replaying a removal is idempotent.
    func finishRemoval() throws {
        guard hasPendingRemoval else { return }
        try checkFolders()
        let plan = try pendingRemoval.load(RemovalPlan.self)
        let kept = try history.load(WorkList.self)
        let fm = FileManager.default
        // A crash before the atomic history write leaves the old history and all files intact.
        if plan.boards.isDisjoint(with:kept.items.map(\.id)) {
            defer { signalRequestChange() }
            // The new checkpoint includes the latest edit for every retained board.
            // Never let recovery bring back an image or text the user has deleted.
            let paths = [editing,recovery] + plan.requests.map(folder) + plan.assets.subtracting(kept.items.flatMap(\.referencedAssets)).map(asset)
            for url in paths {
                if url == editing || url == recovery, fm.fileExists(atPath:url.path) {
                    let type = try url.resourceValues(forKeys:[.isRegularFileKey])
                    guard type.isRegularFile == true else { throw PadError("復旧用ファイルを確認できません。") }
                }
                do { try fm.removeItem(at:url) }
                catch let error as CocoaError where error.code == .fileNoSuchFile { continue }
            }
            if !kept.items.isEmpty { try recovery.save(kept) }
        }
        try fm.removeItem(at:pendingRemoval)
    }

    // Returns false only if the index was committed but some disk cleanup is still pending.
    func removeHistory(_ scope: HistoryRemoval, removing: [Board], keeping: WorkList) throws -> Bool {
        try locked {
            try checkFolders()
            try finishRemoval()
            let fm = FileManager.default
            let ids = Set(removing.map(\.id))
            if fm.fileExists(atPath:history.path) {
                let stored = try history.load([Board].self)
                guard Set(stored.map(\.id)) == ids.union(keeping.items.map(\.id)) else {
                    throw PadError("作業一覧が変わりました。アプリを開き直してください。")
                }
            }
            var images = Set(removing.flatMap(\.referencedAssets))
            var sharesToDelete = Set(removing.compactMap(\.sourceRequest))
            switch scope {
            case .selected:
                for dir in try fm.contentsOfDirectory(at:shares,includingPropertiesForKeys:nil) {
                    guard let id = UUID(uuidString:dir.lastPathComponent) else { continue }
                    // Even an interrupted publication may have left a snapshot on disk.
                    let owner = (try? dir.child("request.json").load(Request.self).boardID)
                        ?? (try? dir.child("board.json").load(Board.self).id)
                    guard let owner else {
                        throw PadError("共有履歴の一部を読み込めず、削除する画像を特定できませんでした。保存先を確認してください。")
                    }
                    if ids.contains(owner) { sharesToDelete.insert(id) }
                }
            case .all:
                // Include orphaned images and unfinished shares, but leave settings and unrelated files alone.
                for url in try fm.contentsOfDirectory(at:assets,includingPropertiesForKeys:nil)
                    where url.pathExtension == "png" {
                    if let id = UUID(uuidString:url.deletingPathExtension().lastPathComponent) { images.insert(id) }
                }
                for url in try fm.contentsOfDirectory(at:shares,includingPropertiesForKeys:nil) {
                    if let id = UUID(uuidString:url.lastPathComponent) { sharesToDelete.insert(id) }
                }
            }
            try pendingRemoval.save(RemovalPlan(boards:ids,assets:images,requests:sharesToDelete))
            do { try history.save(keeping) }
            catch {
                try? fm.removeItem(at:pendingRemoval)
                throw error
            }
            do { try finishRemoval(); return true }
            catch { return false }
        }
    }
}

extension Pad {
    func removeHistory(_ scope: HistoryRemoval) throws {
        textField?.finish()
        try flushChanges()
        let removed: [Board]
        let kept: [Board]
        switch scope {
        case .selected(let ids):
            guard !ids.isEmpty else { return }
            removed = recent.filter { ids.contains($0.id) }
            guard removed.count == ids.count else { throw PadError("選択した作業が見つかりません。") }
            kept = recent.filter { !ids.contains($0.id) }
        case .all:
            removed = recent
            kept = []
        }
        let deleted = Set(removed.map(\.id))
        // Stay at the same spot in a long list. Prefer the next surviving
        // thumbnail, then the previous one if we just removed the last row.
        let position = recent.prefix { $0.id != board?.id }.filter { !deleted.contains($0.id) }.count
        let next = board == nil ? kept.first : (position < kept.count ? kept[position] : kept.last)
        let complete = try historyStorage.remove(scope,removing:removed,keeping:WorkList(kept,activeID:next?.id))
        maintenanceIssue = historyStorage.maintenanceIssue
        recent = kept
        if board?.id != next?.id {
            canvas?.resetViewport()
            selectedIDs.removeAll()
            past = []; future = []
            board = nil
            image = nil
            restoreFirstAvailable()
        } else {
            // Walk in undo/redo order. A move that only affected a deleted
            // image is now a no-op and must not consume the next shortcut.
            func retained(_ stack: [EditStep]) -> [EditStep] {
                var sequence = kept.map(\.id)
                var result = [EditStep]()
                for step in stack.reversed() {
                    switch step {
                    case .marks(let marks):
                        let live = marks.filter { !deleted.contains($0.key) }
                        if !live.isEmpty { result.append(.marks(live)) }
                    case .order(let order):
                        let live = order.filter { !deleted.contains($0) }
                        if live != sequence {
                            result.append(.order(live))
                            sequence = live
                        }
                    }
                }
                return result.reversed()
            }
            past = retained(past)
            future = retained(future)
        }
        message = nil
        refresh()
        Task { await HistoryThumbnails.shared.clear() }
        guard complete else { throw pauseAfterRemoval() }
    }
}
