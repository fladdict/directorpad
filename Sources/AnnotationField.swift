import AppKit

// Only the field editor holds the draft. The board gets one change on completion.
final class AnnotationField: NSTextField, NSTextFieldDelegate {
    let mark: Mark
    private let boardID: UUID

    init(mark: Mark, boardID: UUID) {
        self.mark = mark
        self.boardID = boardID
        super.init(frame:.zero)
        stringValue = mark.text
        delegate = self
        isBordered = false
        isBezeled = false
        usesSingleLineMode = true
        cell?.isScrollable = true
        focusRingType = .none
        drawsBackground = true
        let color = NSColor(hex:mark.color)
        textColor = color
        backgroundColor = color.greenComponent > 0.6 ? .black : .white
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.borderColor = NSColor.systemBlue.cgColor
        layer?.borderWidth = 1
        setAccessibilityLabel("注釈の文字")
    }

    required init?(coder: NSCoder) { fatalError() }

    func begin(in canvas: DrawingView) {
        canvas.addSubview(self)
        canvas.pad.textField = self
        position(in:canvas)
        selectText(nil)
        // IMEs can change the marked range before a text change is committed.
        if let editor = currentEditor() {
            NotificationCenter.default.addObserver(self,selector:#selector(updatePosition),
                name:NSTextView.didChangeSelectionNotification,object:editor)
        }
        canvas.needsDisplay = true
    }

    func position(in canvas: DrawingView) {
        guard superview === canvas else { return }
        let zoom = canvas.scale
        let point = mark.points[0]
        let paper = canvas.paper
        let size = min(60,max(13,mark.width * 5.5 * zoom * (mark.stretch?.height ?? 1)))
        let face = NSFont.systemFont(ofSize:size,weight:.semibold)
        if font != face { font = face }
        let text = currentEditor()?.string ?? stringValue
        let length = ceil((text as NSString).size(withAttributes:[.font:face]).width)
        let w = min(max(100,paper.width+8),max(100,length+24))
        let h = ceil(intrinsicContentSize.height)+4
        let width = min(w,max(1,canvas.bounds.width-8))
        let x = min(paper.minX+point.x*zoom-2,paper.maxX-2-length,canvas.bounds.maxX-width-4)
        let y = min(paper.minY+point.y*zoom,paper.maxY+4-h,canvas.bounds.maxY-h-4)
        let next = CGRect(x:max(0,paper.minX-2,x),y:max(0,y),width:width,height:h)
        if frame != next { frame = next }
        if length+8 <= width, let clip = currentEditor()?.superview as? NSClipView, clip.bounds.minX > 0 {
            clip.scroll(to:.zero)
        }
    }

    @objc private func updatePosition() {
        if let canvas = superview as? DrawingView { position(in:canvas) }
    }

    func controlTextDidChange(_ notification: Notification) { updatePosition() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        switch command {
        case #selector(NSResponder.cancelOperation(_:)):
            finish(cancel:true)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            finish()
        default: return false
        }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        finish()
    }

    func finish(cancel: Bool = false) {
        guard let canvas = superview as? DrawingView, canvas.pad.textField === self else { return }
        let pad = canvas.pad
        let draft = currentEditor()?.string ?? stringValue
        NotificationCenter.default.removeObserver(self,name:NSTextView.didChangeSelectionNotification,object:nil)
        pad.textField = nil
        delegate = nil
        if currentEditor() != nil {
            abortEditing()
            window?.makeFirstResponder(canvas)
        }
        removeFromSuperview()
        canvas.needsDisplay = true
        guard let board = pad.board, board.id == boardID else { return }
        if !cancel, let changed = mark.editingText(draft,in:board.size) { pad.commit(changed) }
        if pad.tool == .select { pad.selection = mark.id }
    }
}

extension Mark {
    func editingText(_ draft: String, in size: CGSize) -> Mark? {
        let value = String(draft.prefix(180)).components(separatedBy:.newlines).joined(separator:" ")
        guard !value.trimmingCharacters(in:.whitespaces).isEmpty, value != text else { return nil }
        var item = self
        item.text = value
        item.fitText(in:size)
        return item
    }

    mutating func fitText(in size: CGSize) {
        let rect = imageBounds
        width *= min(1,size.width / max(1,rect.width),size.height / max(1,rect.height))
        let fit = imageBounds
        points[0].x += max(-fit.minX,min(0,size.width-fit.maxX))
        points[0].y += max(-fit.minY,min(0,size.height-fit.maxY))
    }
}
