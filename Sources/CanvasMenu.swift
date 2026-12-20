import AppKit

final class CommandItem: NSMenuItem {
    let run: () -> Void
    init(_ title: String, key: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title:title,action:#selector(invoke),keyEquivalent:key)
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func invoke() { run() }
}

extension DrawingView {
    override func menu(for event: NSEvent) -> NSMenu? {
        pad.textField?.finish()
        window?.makeFirstResponder(self)
        return annotationMenu(at:location(event))
    }

    func annotationMenu(at p: CGPoint) -> NSMenu {
        let pad = self.pad
        let menu = NSMenu()
        func add(_ name: String, _ key: String = "", _ handler: @escaping () -> Void) {
            menu.addItem(CommandItem(name,key:key,run:handler))
        }
        // The context menu should follow the same grips and frame as dragging.
        let hit: Mark?
        switch target(at:p) {
        case let .body(id): hit = pad.board?.marks.first { $0.id == id }
        case .group, .box, .endpoint, .bend: hit = pad.selectedMarks.first
        case .empty: hit = nil
        }
        if let hit {
            if pad.tool != .select { pad.tool = .select }
            if !pad.selectedIDs.contains(hit.id) { pad.selection = hit.id }
            if let mark = pad.selectedMark {
                if mark.tool == .text {
                    add("文字を編集") { [weak self] in self?.editText(mark) }
                }
                if mark.tool.isSegment {
                    add(mark.tool == .arrow ? "直線に変更" : "矢印に変更") { pad.toggleArrow() }
                    if mark.tool == .arrow {
                        add("向きを反転") { pad.reverseArrow() }
                        if mark.bend != nil { add("矢印をまっすぐに戻す") { pad.straightenArrow() } }
                    }
                } else if mark.angle != 0 {
                    add("回転を戻す") { pad.resetRotation() }
                }
            }
            let colors = NSMenu()
            for hex in Pad.colors {
                let item = CommandItem(Pad.colorNames[hex] ?? hex,key:"") { pad.setColor(hex) }
                if pad.selectedMarks.allSatisfy({ $0.color == hex }) { item.state = .on }
                colors.addItem(item)
            }
            menu.addItem(withTitle:"色",action:nil,keyEquivalent:"").submenu = colors
            for text in [false,true] where pad.selectedMarks.contains(where:{ ($0.tool == .text) == text }) {
                let sub = NSMenu()
                for (value,name) in zip(text ? Pad.fontSizes : Pad.widths,text ? ["小","中","大"] : ["細い","標準","太い"]) {
                    sub.addItem(CommandItem(name,key:"") { pad.setSize(value,text:text) })
                }
                menu.addItem(withTitle:text ? "文字サイズ" : "線の太さ",action:nil,keyEquivalent:"").submenu = sub
            }
            menu.addItem(.separator())
            add("最前面へ") { pad.arrange(front:true) }
            add("最背面へ") { pad.arrange(front:false) }
            menu.addItem(.separator())
            add("カット","x") { pad.copySelection(to:.general,cut:true) }
            add("コピー","c") { pad.copySelection(to:.general) }
            add("複製","d",pad.duplicate)
            add("削除") { pad.deleteSelected() }
            menu.addItem(.separator())
        } else {
            pad.selection = nil
            if pad.board?.marks.isEmpty == false { add("すべての注釈を選択","a",pad.selectAllMarks) }
        }
        if NSPasteboard.general.types?.contains(Pad.annotationType) == true {
            add("ここに貼り付け") { pad.pasteAnnotations(from:.general,at:p) }
        }
        add("注釈付き画像をコピー") { pad.copy() }
        if hit == nil {
            menu.addItem(.separator())
            add("拡大","+",pad.zoomIn)
            add("縮小","-",pad.zoomOut)
            add("全体を表示","0",pad.fitCanvas)
        }
        return menu
    }
}
