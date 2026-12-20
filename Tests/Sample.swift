import AppKit

func testSample(_ png: Data) throws {
    guard let path = ProcessInfo.processInfo.environment["DIRECTORPAD_TEST_BUNDLE"],
          let bundle = Bundle(url:URL(fileURLWithPath:path)) else {
        throw PadError("サンプルのテストには ./build.sh test で作成したアプリが必要です。")
    }
    let root = FileManager.default.temporaryDirectory.child("SampleTests-"+UUID().uuidString)
    let defaults = UserDefaults.standard
    let previous = defaults.object(forKey:"tool")
    defer {
        defaults.set(previous,forKey:"tool")
        try? FileManager.default.removeItem(at:root)
    }
    let source = CaptureStub()
    let pad = Pad(try Store(root:root),captureSource:source)
    let window = NSWindow(contentRect:CGRect(x:0,y:0,width:800,height:550),
                          styleMask:.borderless,backing:.buffered,defer:false)
    let canvas = DrawingView(pad)
    window.contentView = canvas
    pad.window = window
    precondition(pad.board == nil && pad.recent.isEmpty)
    pad.tool = .pen
    try pad.openSample(in:bundle)
    guard let first = pad.board, let arrow = first.marks.first(where:{ $0.tool == .arrow }),
          let comment = first.marks.first(where:{ $0.tool == .text && !$0.text.isEmpty }) else {
        throw PadError("サンプルの矢印とコメントを確認できません。")
    }
    precondition(pad.tool == .select && pad.past.isEmpty && pad.recent == [first])
    precondition(first.revision == 0 && first.sourceRequest == nil && first.note.isEmpty)
    precondition(CGRect(x:0,y:0,width:first.width,height:first.height).contains(first.marks.extent))
    precondition(defaults.string(forKey:"tool") == Tool.pen.rawValue)
    precondition(source.checks == 0 && source.starts == 0 && !pad.showCaptureHelp)
    precondition(!pad.mcpEnabled && pad.requests.isEmpty)
    precondition(arrow.arrowControl != nil && pad.guidedSample)
    for size in [CGSize(width:651,height:428), CGSize(width:856,height:578), CGSize(width:1190,height:428)] {
        window.setContentSize(size)
        let guides = canvas.sampleGuides
        let labels = guides.filter { $0.tool == .text }
        precondition(labels.count == 3 && labels.allSatisfy { !$0.imageBounds.intersects(canvas.paper) })
        precondition(canvas.bounds.contains(guides.extent))
        precondition(guides.filter { $0.arrowControl != nil }.count == 3)
        precondition(labels.allSatisfy { guide in !first.marks.contains { $0.text == guide.text } })
    }
    canvas.zoomBy(1.25)
    precondition(canvas.sampleGuides.isEmpty)
    canvas.resetViewport()
    precondition(canvas.sampleGuides.count == 6)
    let marked = try pad.historyPNG(first.id)
    let exported = try Drawing.export(pad.image,board:first)
    precondition(marked == exported && first.sharingSnapshot.marks == first.marks)
    try pad.clearHistoryMarks([first.id])
    let plain = try pad.historyPNG(first.id)
    precondition(marked != plain && pad.board?.marks.isEmpty == true)
    pad.undo()
    precondition(pad.board?.marks == first.marks)
    // Grabbing an unselected curve still moves the entire arrow.
    let center = arrow.bendHandle(scale:canvas.scale)!
    canvas.beginDrag(at:center)
    canvas.drag(to:CGPoint(x:center.x,y:center.y+40),snap:false)
    canvas.finishDrag()
    precondition(pad.selectedMark == arrow.offset(0,40))
    precondition(canvas.sampleGuides.contains { $0.text.contains("◇") })
    pad.undo()
    canvas.beginDrag(at:comment.bounds.center,clickCount:2)
    canvas.finishDrag()
    let editor = pad.textField!.currentEditor() as! NSTextView
    editor.insertText("少し右へ",replacementRange:editor.selectedRange())
    window.makeFirstResponder(canvas)
    let edited = pad.board!
    precondition(edited.marks.first(where:{ $0.id == comment.id })?.text == "少し右へ")
    precondition(edited.marks.contains(arrow) && pad.textField == nil)
    pad.selection = nil
    precondition(canvas.sampleGuides.contains { $0.text.contains("⇧⌘2") })
    pad.tool = .arrow
    precondition(canvas.sampleGuides.contains { $0.text.contains("V ") })
    pad.tool = .pen
    precondition(Pad(pad.store,captureSource:source).board == edited)
    print("PASS  bundled sample opens locally with editable marks, undo, export and restoration")

    try pad.open(png)
    precondition(pad.tool == .pen && pad.board?.marks.isEmpty == true && canvas.sampleGuides.isEmpty)
    let other = pad.board!
    try pad.openSample(in:bundle)
    let second = pad.board!
    precondition(pad.recent == [second,other,edited] && second.id != first.id)
    precondition(second.placement.asset != first.placement.asset)
    precondition(Set(second.marks.map(\.id)).isDisjoint(with:first.marks.map(\.id)))
    let fresh = try pad.historyPNG(second.id)
    precondition(fresh == marked)
    try pad.show(edited)
    precondition(pad.tool == .pen && pad.board == edited && canvas.sampleGuides.isEmpty)
    precondition(source.checks == 0 && source.starts == 0 && pad.requests.isEmpty)
    print("PASS  independent sample copies, preserved edits, previous tool and no capture or sharing")
}
