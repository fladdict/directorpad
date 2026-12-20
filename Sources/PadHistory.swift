import AppKit

struct SaveProblem {
    let conflict: Bool
    let detail: String
    init(_ error: Error) {
        conflict = error is HistoryConflict
        detail = error.localizedDescription
    }
}

extension Pad {
    var workList: WorkList { WorkList(recent,activeID:board?.id) }

    func reloadHistory() {
        guard saveProblem == nil else { return }
        do {
            let items = try historyStorage.load()
            installHistory(items)
        } catch {
            let explanation = store.hasPendingRemoval
                ? "削除が完了していません。保存先の空き容量とアクセス権を確認して再試行してください。完了まで MCP の共有は停止します。"
                : error.localizedDescription
            historyProblem = explanation
            failure = explanation
        }
    }

    private func installHistory(_ items: [Board]) {
        historyProblem = nil
        failure = nil
        maintenanceIssue = historyStorage.maintenanceIssue
        recent = items
        image = nil
        board = nil
        past = []; future = []; selection = nil
        restoreFirstAvailable()
    }

    func pauseAfterRemoval() -> PadError {
        let text = "削除が完了していません。保存先を確認し、再試行してください。完了まで MCP の共有は停止します。"
        historyProblem = text
        return PadError(text)
    }

    func recoverHistory(archivingIn folder: URL) throws {
        guard historyProblem != nil, saveProblem == nil else { return }
        let items = try historyStorage.recover(archivingIn:folder)
        installHistory(items)
        notify("作業一覧を復旧しました")
    }

    private func loadImage(_ target: Board) throws -> NSImage {
        let data = try Data(contentsOf:store.asset(target.placement.asset),options:.mappedIfSafe)
        let cg = try Raster.decode(data,pngOnly:true)
        guard cg.width == target.width, cg.height == target.height else {
            throw PadError("保存した画像と注釈のサイズが一致しません。元の画像ファイルを確認してください。")
        }
        return Drawing.display(cg)
    }

    func restoreFirstAvailable() {
        let preferred = recent.first { $0.id == historyStorage.activeID }
        let items = preferred.map { target in [target] + recent.filter { $0.id != target.id } } ?? recent
        for item in items {
            if let raster = try? loadImage(item) {
                display(item,image:raster)
                break
            }
        }
        if items.first?.id != board?.id {
            failure = "前回の画像を開けませんでした。「保存とプライバシー」で保存先を確認してください。作業一覧と注釈は残っています。"
        }
    }

    private func display(_ target: Board, image raster: NSImage, initialTool: Tool? = nil) {
        showCaptureHelp = false
        canvas?.resetViewport()
        self.initialTool = initialTool
        image = raster
        board = target
        past = []; future = []; selection = nil
    }

    func show(_ item: Board) throws {
        textField?.finish()
        guard item.id != board?.id else { return }
        try flushChanges()
        guard let target = recent.first(where:{ $0.id == item.id }) else {
            throw PadError("その作業は一覧にありません。")
        }
        let raster = try loadImage(target)
        try historyStorage.select(WorkList(recent,activeID:target.id))
        maintenanceIssue = historyStorage.maintenanceIssue
        display(target,image:raster)
    }

    // Resolve the IDs again after finishing a draft. A menu can outlive the row it came from.
    private func historyItems(_ ids: Set<UUID>) throws -> [Board] {
        textField?.finish()
        let items = recent.filter { ids.contains($0.id) }
        guard !items.isEmpty, items.count == ids.count else { throw PadError("選択した作業が見つかりません。") }
        return items
    }

    func historyImage(_ id: UUID) throws -> (NSImage,Board) {
        let item = try historyItems([id])[0]
        if board?.id == id, let image { return (image,item) }
        return try (loadImage(item),item)
    }

    func historyPNG(_ id: UUID) throws -> Data {
        let (image,item) = try historyImage(id)
        return try Drawing.export(image,board:item)
    }

    @discardableResult
    func duplicateHistory(_ ids: Set<UUID>) throws -> Set<UUID> {
        let items = try historyItems(ids)
        try flushChanges()
        let raster = try historyImage(items[0].id).0
        // A PNG is immutable. Only the last reference removes it from disk.
        // New placements, marks and requests must have independent identities.
        var updated = [Board]()
        var copies = [Board]()
        for item in recent {
            updated.append(item)
            guard ids.contains(item.id) else { continue }
            guard FileManager.default.isReadableFile(atPath:store.asset(item.placement.asset).path) else {
                throw PadError("複製元の画像を読み込めませんでした。")
            }
            let copy = item.duplicate(asset:item.placement.asset)
            updated.append(copy)
            copies.append(copy)
        }
        try historyStorage.select(WorkList(updated,activeID:copies[0].id))
        maintenanceIssue = historyStorage.maintenanceIssue
        recent = updated
        display(copies[0],image:raster)
        notify(copies.count == 1 ? "画像を複製しました" : "\(copies.count)枚の画像を複製しました")
        return Set(copies.map(\.id))
    }

    func clearHistoryMarks(_ ids: Set<UUID>) throws {
        let items = try historyItems(ids)
        try flushChanges()
        let marked = items.filter { !$0.marks.isEmpty }
        guard !marked.isEmpty else { return }
        if items.count == 1 { try show(items[0]) }
        let cleared = MarkSnapshot(uniqueKeysWithValues:marked.map { ($0.id,[]) })
        remember(.marks(try restoreMarks(cleared)))
        notify("注釈を消しました　⌘Z で取り消す")
    }

    // Single-board edits keep their normal fast autosave path. A change spanning
    // other boards must commit the whole list before moving either undo stack.
    func restoreMarks(_ changes: MarkSnapshot) throws -> MarkSnapshot {
        if var current = board, changes.count == 1, let marks = changes[current.id] {
            let inverse = [current.id:current.marks]
            current.marks = marks
            selectedIDs.formIntersection(marks.map(\.id))
            save(current)
            return inverse
        }
        try flushChanges()
        var inverse = MarkSnapshot()
        var updated = recent
        for index in updated.indices {
            let id = updated[index].id
            guard let marks = changes[id] else { continue }
            inverse[id] = updated[index].marks
            updated[index].marks = marks
            updated[index].advanceRevision()
        }
        guard inverse.count == changes.count else { throw PadError("選択した作業が見つかりません。") }
        let current = updated.first { $0.id == board?.id }
        try historyStorage.replaceEdits(from:workList,to:WorkList(updated,activeID:current?.id))
        maintenanceIssue = historyStorage.maintenanceIssue
        recent = updated
        if let current, changes[current.id] != nil {
            board = current
            selectedIDs.formIntersection(current.marks.map(\.id))
        }
        return inverse
    }

    func open(_ data: Data, source: UUID? = nil) throws {
        try importImage(data) { Board(width:$0.width,height:$0.height,sourceRequest:source) }
    }

    func trySample() {
        attempt { try openSample(in:.main) }
    }

    func openSample(in bundle: Bundle) throws {
        guard let jpg = bundle.url(forResource:"Sample",withExtension:"jpg"),
              let json = bundle.url(forResource:"Sample",withExtension:"json"),
              let data = try? Data(contentsOf:jpg),
              let sample = try? json.load(Board.self), !sample.marks.isEmpty else {
            throw PadError("サンプル画像と注釈を読み込めませんでした。")
        }
        try importImage(data,initialTool:.select) { image in
            guard sample.width == image.width, sample.height == image.height else {
                throw PadError("サンプル画像と注釈のサイズが一致しません。")
            }
            return sample.duplicate(asset:UUID())
        }
        sampleID = board?.id
        window?.makeFirstResponder(canvas)
    }

    private func importImage(_ data: Data, initialTool: Tool? = nil,
                             makeBoard: (CGImage) throws -> Board) throws {
        textField?.finish()
        try flushChanges()
        let cg = try Raster.decode(data)
        let item = try makeBoard(cg)
        pendingImport = try Raster.storablePNG(cg)
        recent.insert(item,at:0)
        display(item,image:Drawing.display(cg),initialTool:initialTool)
        // A new capture may have no other copy. Keep it available even on a full disk.
        try persistChanges()
    }

    private func persistChanges() throws {
        guard let board else { return }
        do {
            if let png = pendingImport {
                try historyStorage.select(workList,importing:png)
                pendingImport = nil
            } else if board.id != historyStorage.activeID {
                // If the previous image was missing, retain its latest annotations too.
                try historyStorage.select(workList)
            } else {
                try historyStorage.saveEdit(board)
            }
            saveProblem = nil
            maintenanceIssue = historyStorage.maintenanceIssue
        } catch {
            saveProblem = SaveProblem(error)
            throw error
        }
    }

    func save(_ changed: Board) {
        guard historyProblem == nil, changed.id == board?.id,
              let index = recent.firstIndex(where:{ $0.id == changed.id }) else { return }
        var item = changed
        item.advanceRevision()
        board = item
        recent[index] = item
        do { try persistChanges() }
        catch { /* The persistent banner keeps the latest unsaved revision available. */ }
    }

    // All paths that replace a canvas, delete history, publish or quit go through this guard.
    func flushChanges() throws {
        if let historyProblem { throw PadError(historyProblem) }
        if saveProblem != nil { try persistChanges() }
    }

    func retrySaving() {
        textField?.finish()
        do {
            try flushChanges()
            if maintenanceIssue != nil {
                try historyStorage.select(workList)
                maintenanceIssue = historyStorage.maintenanceIssue
            }
            if maintenanceIssue == nil { notify("保存しました") }
        } catch { failure = "保存できませんでした。\n" + error.localizedDescription }
    }

    // Only on explicit request. Start from the latest disk state and make an independent copy.
    func keepConflictCopy() throws {
        textField?.finish()
        guard saveProblem?.conflict == true, let board, let image,
              let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil) else {
            throw PadError("編集中の画像を確認できません。")
        }
        let latest = HistoryStorage(store)
        let items = try latest.load()
        let copy = Board(width:board.width,height:board.height,marks:board.marks,note:board.note)
        let ordered = [copy] + items
        try latest.select(WorkList(ordered),importing:Raster.storablePNG(cg))
        historyStorage = latest
        pendingImport = nil
        saveProblem = nil
        maintenanceIssue = latest.maintenanceIssue
        recent = ordered
        display(copy,image:image)
        notify("編集内容を別の作業として保存しました")
    }

    func prepareToQuit() throws {
        textField?.finish()
        guard historyProblem == nil else { return }
        try flushChanges()
        do { try historyStorage.prepareToQuit(workList) }
        catch {
            // A second writer can appear after the last successful edit. Keep the
            // same retry/copy actions available if the user returns from ⌘Q.
            if board != nil { saveProblem = SaveProblem(error) }
            throw error
        }
    }
}
