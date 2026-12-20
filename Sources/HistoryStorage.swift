import Foundation

extension Store {
    // The v1 list is a checkpoint. Between checkpoints only the open board changes.
    var editing: URL { root.child("editing.json") }
    var recovery: URL { root.child("recovery.json") }
}

// Held for the lifetime of the GUI process only. MCP processes have their own locks.
final class EditorLease {
    private let fd: Int32

    init?(_ store: Store) throws {
        let file = store.root.child("editor.lock")
        let handle = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard handle >= 0 else { throw PadError("作業一覧の使用状況を確認できません。保存先のアクセス権を確認してください。") }
        guard flock(handle, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            close(handle)
            if busy { return nil }
            throw PadError("作業一覧を開けません。保存先を確認してください。")
        }
        fd = handle
    }

    deinit { close(fd) }
}

struct HistoryConflict: LocalizedError {
    var errorDescription: String? { "別の操作で作業一覧が更新されました。上書きせずに停止しました。" }
}

// Detect a replaced or edited file even when the set of board IDs has not changed.
// A transient failure can be retried once the original bytes are back in place.
private struct HistoryFile {
    struct Stamp: Equatable {
        let inode: ino_t
        let size: off_t
        let seconds: Int
        let nanos: Int
    }

    let url: URL
    let bytes: Data?
    private var stamp: Stamp?

    private static func inspect(_ url: URL) throws -> Stamp? {
        var info = stat()
        guard lstat(url.path,&info) == 0 else {
            if errno == ENOENT { return nil }
            throw PadError("保存ファイルを確認できません。アクセス権を確認してください。")
        }
        guard info.st_mode & S_IFMT == S_IFREG else {
            throw PadError("「" + url.lastPathComponent + "」が通常のファイルではありません。保存先を確認してください。")
        }
        return Stamp(inode:info.st_ino,size:info.st_size,seconds:info.st_mtimespec.tv_sec,nanos:info.st_mtimespec.tv_nsec)
    }

    init(_ url: URL) throws {
        self.url = url
        stamp = try Self.inspect(url)
        bytes = stamp == nil ? nil : try Data(contentsOf:url)
    }

    private init(_ url: URL, saved: Data?) {
        self.url = url
        bytes = saved
        stamp = try? Self.inspect(url)
    }

    func verify() throws {
        let current = try Self.inspect(url)
        if current == stamp, (current != nil) == (bytes != nil) { return }
        guard try HistoryFile(url).bytes == bytes else { throw HistoryConflict() }
    }

    mutating func write(_ data: Data) throws {
        try data.write(to:url,options:.atomic)
        self = HistoryFile(url,saved:data)
    }

    mutating func clear() throws {
        guard bytes != nil else { return }
        try FileManager.default.removeItem(at:url)
        self = HistoryFile(url,saved:nil)
    }
}

private struct HistoryFiles {
    var list: HistoryFile
    var edit: HistoryFile
    var backup: HistoryFile

    init(_ store: Store) throws {
        list = try HistoryFile(store.history)
        edit = try HistoryFile(store.editing)
        backup = try HistoryFile(store.recovery)
    }

    func verify() throws {
        try list.verify()
        try edit.verify()
        try backup.verify()
    }

    // A crash can leave a draft whose exact contents have already been checkpointed.
    func applyingEdit(to list: WorkList) throws -> WorkList {
        guard let data = edit.bytes else { return list }
        let updated = try JSONDecoder().decode(Board.self,from:data)
        guard let index = list.items.firstIndex(where:{ $0.id == updated.id }) else { throw HistoryConflict() }
        let old = list.items[index]
        if old == updated { return list }
        guard old.placement.asset == updated.placement.asset, old.size == updated.size,
              old.sourceRequest == updated.sourceRequest, old.revision < updated.revision else {
            throw HistoryConflict()
        }
        var result = list.items
        result[index] = updated
        return WorkList(result,activeID:updated.id)
    }

    static func decode(_ data: Data) throws -> WorkList {
        try JSONDecoder().decode(WorkList.self,from:data)
    }

    func read() throws -> WorkList {
        guard let data = list.bytes else {
            guard edit.bytes == nil, backup.bytes == nil else { throw PadError("作業一覧が見つかりません。") }
            return WorkList([])
        }
        return try applyingEdit(to:Self.decode(data))
    }

    // Never offer a lossy downgrade. Only salvage known v1 records, and only on user request.
    func recoveryCandidate() throws -> WorkList {
        for data in [list.bytes,edit.bytes,backup.bytes].compactMap({ $0 }) {
            guard let json = try? JSONSerialization.jsonObject(with:data) else { continue }
            let objects = (json as? [Any] ?? [json]).compactMap { $0 as? JSON }
            for object in objects {
                if let version = object["schemaVersion"] {
                    guard let number = version as? Int else {
                        throw PadError("対応していない保存形式です。作業一覧は変更していません。")
                    }
                    if number != 1 { throw UnsupportedBoardVersion(version:number) }
                }
            }
        }

        let previous = backup.bytes.flatMap { try? Self.decode($0) } ?? WorkList([])
        var candidates = [Board]()
        var current: UUID?
        if let data = list.bytes, let rows = try? JSONSerialization.jsonObject(with:data) as? [Any] {
            let fallback = Dictionary(uniqueKeysWithValues:previous.items.map { ($0.id,$0) })
            var seen = Set<UUID>()
            for case let row as JSON in rows {
                guard let key = row["id"] as? String, let id = UUID(uuidString:key), seen.insert(id).inserted else { continue }
                let board = try? JSONDecoder().decode(Board.self,from:JSONSerialization.data(withJSONObject:row))
                if let valid = board ?? fallback[id] {
                    candidates.append(valid)
                    if row["isCurrent"] as? Bool == true { current = id }
                }
            }
        } else {
            candidates = previous.items
        }
        if current == nil, candidates.contains(where:{ $0.id == previous.activeID }) {
            current = previous.activeID
        }
        let result = WorkList(candidates,activeID:current)
        return (try? applyingEdit(to:result)) ?? result
    }

    func archive(in directory: URL) throws {
        let location = directory.child("DirectorPad-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:location,withIntermediateDirectories:false,
                                                 attributes:[.posixPermissions:0o700])
        for file in [list,edit,backup] {
            try file.bytes?.write(to:location.child(file.url.lastPathComponent),options:.withoutOverwriting)
        }
    }
}

// One instance per editor. Callers keep the editable board, this object owns disk state.
final class HistoryStorage {
    let store: Store
    private var files: HistoryFiles?
    private(set) var activeID: UUID?
    private var recoveryList = WorkList([])
    var recoveryBoards: [Board] { recoveryList.items }
    private(set) var maintenanceIssue: String?

    init(_ store: Store) { self.store = store }

    func load() throws -> [Board] {
        try store.historyLocked {
            files = nil
            recoveryList = WorkList([])
            maintenanceIssue = nil
            if store.hasPendingRemoval { try store.locked { try store.finishRemoval() } }
            let snapshot = try HistoryFiles(store)
            files = snapshot
            do {
                let list = try snapshot.read()
                activeID = list.activeID
                return list.items
            }
            catch let error as UnsupportedBoardVersion { throw error }
            catch {
                recoveryList = try snapshot.recoveryCandidate()
                throw PadError("作業一覧の一部を読み込めませんでした。元のファイルは変更していません。")
            }
        }
    }

    private func check() throws {
        guard let files, !store.hasPendingRemoval else {
            throw PadError("保存先を確認し、作業一覧を読み直してください。")
        }
        try files.verify()
    }

    func saveEdit(_ board: Board) throws {
        guard activeID == board.id else { throw HistoryConflict() }
        let data = try JSONEncoder().encode(board)
        try store.historyLocked {
            try check()
            try files?.edit.write(data)
            // Older installations have only recent.json. Add redundancy on the first edit.
            if files?.backup.bytes == nil, let original = files?.list.bytes {
                updateBackup(original)
            }
        }
    }

    func whileCurrent<T>(_ body: () throws -> T) throws -> T {
        try store.historyLocked {
            try check()
            return try body()
        }
    }

    private func updateBackup(_ data: Data) {
        do {
            try files?.backup.write(data)
            maintenanceIssue = nil
        } catch {
            maintenanceIssue = "作業は保存済みです。復旧用ファイルを更新できませんでした。空き容量とアクセス権を確認してください。"
        }
    }

    // The atomic list write is the commit point. The old edit is now redundant,
    // and read() can safely handle it if cleanup was interrupted.
    private func checkpoint(_ list: WorkList) throws {
        let bytes = try JSONEncoder().encode(list)
        try files?.list.write(bytes)
        activeID = list.activeID
        do {
            try files?.edit.clear()
            updateBackup(bytes)
        } catch {
            maintenanceIssue = "作業は保存済みです。復旧用ファイルを更新できませんでした。空き容量とアクセス権を確認してください。"
        }
    }

    func select(_ list: WorkList, importing png: Data? = nil) throws {
        try store.historyLocked {
            try check()
            if let png {
                guard let item = list.items.first(where:{ $0.id == list.activeID }) else { throw HistoryConflict() }
                let file = store.asset(item.placement.asset)
                guard !FileManager.default.fileExists(atPath:file.path) else { throw HistoryConflict() }
                try png.write(to:file,options:.atomic)
                do { try checkpoint(list) }
                catch { try? FileManager.default.removeItem(at:file); throw error }
            } else {
                try checkpoint(list)
            }
        }
    }

    func replaceEdits(from current: WorkList, to updated: WorkList) throws {
        try store.historyLocked {
            try check()
            // Do not leave an older draft next to a newer revision if the app
            // exits between writing the new list and removing the draft.
            if files?.edit.bytes != nil {
                try checkpoint(current)
                guard files?.edit.bytes == nil else { throw PadError("編集中の作業を保存できませんでした。") }
            }
            try checkpoint(updated)
        }
    }

    func prepareToQuit(_ list: WorkList) throws {
        guard files?.edit.bytes != nil || maintenanceIssue != nil else { return }
        try select(list)
    }

    func remove(_ scope: HistoryRemoval, removing: [Board], keeping: WorkList) throws -> Bool {
        try store.historyLocked {
            try check()
            let complete = try store.removeHistory(scope,removing:removing,keeping:keeping)
            activeID = keeping.activeID
            files = try? HistoryFiles(store)
            maintenanceIssue = nil
            return complete && files != nil
        }
    }

    func recover(archivingIn directory: URL) throws -> [Board] {
        try store.historyLocked {
            try check()
            guard let files, !recoveryBoards.isEmpty else { throw PadError("復旧できる作業がありません。") }
            let target = directory.resolvingSymlinksInPath().standardizedFileURL.pathComponents
            let reserved = [store.assets,store.shares,store.peers]
            guard !reserved.contains(where:{ target.starts(with:$0.resolvingSymlinksInPath().standardizedFileURL.pathComponents) })
            else { throw PadError("作業データを保護するため、画像や共有履歴の保存先とは別のフォルダを選んでください。") }
            try files.archive(in:directory)
            try checkpoint(recoveryList)
            let boards = recoveryBoards
            recoveryList = WorkList([])
            return boards
        }
    }
}
