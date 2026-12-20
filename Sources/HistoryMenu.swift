import AppKit

extension Pad {
    var focusedHistory: HistoryTable? {
        guard historyVisible, panel == nil, window?.attachedSheet == nil else { return nil }
        return window?.firstResponder as? HistoryTable
    }
}

extension HistoryTable {
    // Both the hover button and a secondary click use this menu. Capture IDs
    // at invocation so a later reload can never retarget a destructive action.
    func actions(for id: UUID) -> NSMenu? {
        pad.textField?.finish()
        let selection = selectedIDs
        let ids = selection.contains(id) ? selection : [id]
        let rows = pad.recent.filter { ids.contains($0.id) }
        guard rows.count == ids.count else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let count = ids.count
        func add(_ title: String, _ symbol: String, enabled: Bool = true, _ run: @escaping () -> Void) {
            let item = CommandItem(title,key:"",run:run)
            item.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            item.isEnabled = enabled
            menu.addItem(item)
        }
        if count == 1 {
            add("画像をコピー","doc.on.doc") { [weak self] in self?.copyImage(id) }
            add("PNGで保存…","square.and.arrow.down") { [weak pad] in pad?.exportImage(id) }
            menu.addItem(.separator())
        }
        add(count == 1 ? "複製" : "\(count)枚を複製","plus.square.on.square") { [weak self] in
            self?.duplicateRows(ids)
        }
        let canClear = rows.contains { !$0.marks.isEmpty }
        add(count == 1 ? "注釈をすべて消す" : "\(count)枚の注釈をすべて消す","eraser",enabled:canClear) { [weak pad] in
            guard let pad else { return }
            pad.attempt { try pad.clearHistoryMarks(ids) }
        }
        menu.addItem(.separator())
        add(count == 1 ? "画像を削除…" : "\(count)枚の画像を削除…","trash") { [weak self] in
            self?.confirmDeletion(ids)
        }
        return menu
    }

    func duplicateRows(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        pad.attempt {
            let copies = try pad.duplicateHistory(ids)
            sync(selecting:copies)
            window?.makeFirstResponder(self)
        }
    }

    func copyImage(_ id: UUID) {
        pad.attempt {
            try pad.copyImage(id,to:.general)
            pad.notify("画像をコピーしました")
        }
    }

    func confirmDeletion(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let reply = pad.recent.contains { ids.contains($0.id) && $0.sourceRequest != nil }
        onDelete(HistoryDeletion(ids:ids,includesReply:reply))
    }
}
