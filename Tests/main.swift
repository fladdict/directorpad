import AppKit

if CommandLine.arguments.dropFirst().first == "--measure-history" {
    try measureHistory()
    exit(0)
}

// Run the same stdio loop against a disposable store, never the user's boards.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--test-mcp" {
    MCP(try Store(root:URL(fileURLWithPath:CommandLine.arguments[2]))).run()
    exit(0)
}

final class Client {
    let child = Process()
    let input = Pipe()
    let output = Pipe()
    var id = 0
    init(_ path: URL) throws {
        child.executableURL = URL(fileURLWithPath:CommandLine.arguments[0])
        child.arguments = ["--test-mcp",path.path]
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        _ = try send("initialize",["protocolVersion":"2025-06-18","clientInfo":["name":"Test"]])
        let list = try send("tools/list")
        let tools = (list["tools"] as? [JSON] ?? []).compactMap { $0["name"] as? String }
        precondition(Set(tools) == ["get_canvas","list_canvases","list_shared_requests","get_request","add_result"])
    }
    func stop() {
        input.fileHandleForWriting.closeFile()
        child.waitUntilExit()
    }
    func send(_ method:String, _ params:JSON = [:]) throws -> JSON {
        try start(method,params)
        return try readResponse()
    }
    func start(_ method:String, _ params:JSON = [:]) throws {
        id += 1
        let obj:JSON = ["jsonrpc":"2.0","method":method,"params":params,"id":id]
        try input.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:obj) + Data([10]))
    }
    func cancel() throws {
        let obj:JSON = ["jsonrpc":"2.0","method":"notifications/cancelled","params":["requestId":id]]
        try input.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:obj) + Data([10]))
    }
    func readResponse() throws -> JSON {
        var data = Data()
        while data.last != 10 {
            let next = output.fileHandleForReading.availableData
            guard !next.isEmpty else { throw PadError("child process stopped") }
            data += next
        }
        let result = try JSONSerialization.jsonObject(with:data) as! JSON
        precondition(result["id"] as? Int == id)
        return result["result"] as! JSON
    }
    @discardableResult func call(_ name:String, _ args:JSON = [:], denied:Bool = false) throws -> [JSON] {
        let value = try send("tools/call",["name":name,"arguments":args])
        precondition((value["isError"] as? Bool ?? false) == denied,"\(value)")
        return value["content"] as! [JSON]
    }
}

func testGuide() {
    let size = CaptureGuide.size
    let display = CGRect(x:-1440,y:30,width:1440,height:900)
    for settings in [CGRect(x:-1200,y:340,width:820,height:570),
                     CGRect(x:-1400,y:70,width:800,height:800),nil] {
        let origin = CaptureGuide.origin(size:size,settings:settings,visible:display)
        let frame = CGRect(origin:origin,size:size)
        precondition(display.contains(frame))
        if let settings { precondition(!settings.intersects(frame)) }
    }
    print("PASS  manual capture settings panel, multi-display placement")
}

func testSegments(_ pad: Pad, png: Data) throws {
    try pad.open(png)
    let view = DrawingView(pad)
    view.frame = CGRect(x:0,y:0,width:472,height:304)
    precondition(view.scale == 2)
    precondition(Tool.line.key == "l" && Tool.arrow.key == "a")
    precondition(Set(Tool.allCases.map(\.key)).count == Tool.allCases.count)
    let start = CGPoint(x:20,y:40)
    let end = CGPoint(x:140,y:40)
    pad.tool = .line
    view.beginDrag(at:start)
    view.drag(to:CGPoint(x:140,y:49),snap:true)
    view.finishDrag()
    let line = pad.board!.marks[0]
    precondition(line.tool == .line && line.points == [start,end])
    pad.tool = .select
    let middle = CGPoint(x:80,y:40)
    view.beginDrag(at:middle)
    view.finishDrag()
    precondition(pad.selectedSegment == line)

    // Grab off-center. Crossing another mark should not change the selected endpoint.
    let overlay = Mark(tool:.rectangle,color:"13AA79",width:2,
                       points:[CGPoint(x:10,y:20),CGPoint(x:50,y:50)])
    pad.commit(overlay)
    let history = pad.past.count
    view.beginDrag(at:CGPoint(x:22,y:41))
    view.drag(to:CGPoint(x:30,y:47),snap:false)
    view.drag(to:CGPoint(x:32,y:61),snap:false)
    precondition(pad.selectedSegment == line && pad.past.count == history)
    view.finishDrag()
    let moved = CGPoint(x:30,y:60)
    precondition(pad.selectedSegment?.points == [moved,end] && pad.past.count == history+1)
    pad.undo()
    precondition(pad.selectedSegment == line)
    pad.redo()
    precondition(pad.selectedSegment?.points == [moved,end])
    pad.toggleArrow()
    let arrow = pad.selectedSegment!
    precondition(arrow.tool == .arrow && arrow.id == line.id && arrow.points == [moved,end])
    precondition(arrow.hit(arrow.arrowWings[0],tolerance:0))
    view.beginDrag(at:end)
    view.drag(to:CGPoint(x:280,y:10),snap:false)
    view.finishDrag()
    let edge = CGPoint(x:200,y:10)
    precondition(pad.selectedSegment?.points == [moved,edge])
    view.beginDrag(at:CGPoint(x:202,y:10))
    view.drag(to:CGPoint(x:162,y:60),snap:false)
    view.finishDrag()
    let newEnd = CGPoint(x:160,y:60)
    precondition(pad.selectedSegment?.points == [moved,newEnd])
    view.beginDrag(at:moved)
    view.drag(to:newEnd,snap:false)
    view.finishDrag()
    precondition(pad.selectedSegment?.points == [moved,newEnd], "a collapsed line should revert")
    view.beginDrag(at:newEnd)
    view.drag(to:CGPoint(x:175,y:80),snap:false)
    view.cancelOperation(nil)
    view.finishDrag()
    precondition(pad.selectedSegment?.points == [moved,newEnd])
    view.beginDrag(at:CGPoint(x:90,y:60))
    view.drag(to:CGPoint(x:103,y:70),snap:false)
    view.finishDrag()
    let translated = [CGPoint(x:43,y:70),CGPoint(x:173,y:70)]
    precondition(pad.selectedSegment?.points == translated)
    pad.reverseArrow()
    precondition(pad.selectedSegment?.points == translated.reversed())
    pad.toggleArrow()
    precondition(pad.selectedSegment?.tool == .line)
    let restored = Pad(pad.store)
    precondition(restored.board == pad.board)
    let short = Mark(tool:.line,color:"FF0000",width:2,points:[.zero,CGPoint(x:8,y:0)])
    precondition(short.handle(at:.zero,scale:1) == 0)
    precondition(short.handle(at:CGPoint(x:4,y:0),scale:1) == nil)
    precondition(short.handle(at:CGPoint(x:8,y:0),scale:1) == 1)
    precondition(short.handle(at:CGPoint(x:0,y:6),scale:2) == nil)
    let fixed = CGPoint(x:30,y:60)
    let snapped = CGPoint(x:170,y:210).endpoint(from:fixed,in:pad.board!.size,snap:true)
    precondition(snapped == CGPoint(x:90,y:120))
    print("PASS  line, arrow, handle picking, offset, edges, cancel, undo/redo, snap, flip, persistence")
}

func testBoxes(_ pad: Pad, png: Data, peer: Peer, client: Client) throws {
    try pad.open(png)
    let view = DrawingView(pad)
    view.frame = CGRect(x:0,y:0,width:472,height:304)
    pad.tool = .select
    let rect = Mark(tool:.rectangle,color:"FF0000",width:2,points:[CGPoint(x:60,y:40),CGPoint(x:120,y:80)])
    pad.commit(rect)
    view.beginDrag(at:rect.bounds.center)
    view.finishDrag()
    precondition(pad.selectedMark == rect)
    let size = pad.board!.size
    func close(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x-b.x,a.y-b.y) < 0.00001 }

    // Old documents have neither optional transform key.
    let json = try JSONEncoder().encode(rect)
    let legacy = try JSONDecoder().decode(Mark.self,from:json)
    precondition(legacy.imageTransform.isIdentity)
    for degrees: CGFloat in [0,30,90,174,-75] {
        var item = rect
        item.rotationDegrees = degrees
        let box = view.selectionBox(item)
        for handle in BoxHandle.all {
            let start = box.position(handle)
            precondition(box.handle(at:start) == handle)
            guard case let .resize(x,y) = handle else { continue }
            let opposite = BoxHandle.resize(-x,-y)
            let delta = CGPoint(x:x*5,y:y*7).rotated(item.angle)
            let target = CGPoint(x:start.x+delta.x,y:start.y+delta.y)
            let resized = box.dragging(handle,from:start,to:target,snap:false,in:size)
            let newBox = view.selectionBox(resized)
            precondition(close(box.position(opposite),newBox.position(opposite)))
            precondition(close(target,newBox.position(handle)))
        }
    }
    let box = view.selectionBox(rect)
    let grip = box.position(.rotate)
    view.beginDrag(at:grip)
    view.drag(to:CGPoint(x:130,y:64),snap:true)
    precondition(pad.selectedMark == rect)
    view.finishDrag()
    let turned = pad.selectedMark!
    precondition(abs(turned.rotationDegrees! - 90) < 0.001)
    precondition(turned.hit(CGPoint(x:90,y:87),tolerance:1))
    precondition(!turned.hit(CGPoint(x:62,y:60),tolerance:1))
    pad.undo()
    precondition(pad.selectedMark == rect)
    pad.redo()
    precondition(pad.selectedMark == turned)
    let edge = view.selectionBox(turned).position(.resize(1,0))
    view.beginDrag(at:edge)
    view.drag(to:CGPoint(x:edge.x,y:edge.y+8),snap:false)
    view.cancelOperation(nil)
    view.finishDrag()
    precondition(pad.selectedMark == turned)
    let center = turned.bounds.center
    view.beginDrag(at:center)
    view.drag(to:CGPoint(x:center.x+8,y:center.y-3),snap:false)
    view.finishDrag()
    precondition(close(pad.selectedMark!.bounds.center,CGPoint(x:98,y:57)))
    pad.undo()
    let corner = box.position(.resize(1,1))
    let scaled = box.dragging(.resize(1,1),from:corner,to:CGPoint(x:300,y:180),snap:true,in:size)
    precondition(abs(scaled.bounds.width/scaled.bounds.height-1.5) < 0.00001 && scaled.bounds.maxY <= 120.001)
    for tool in [Tool.pen,.text] {
        let mark = Mark(tool:tool,color:"207BEE",width:2,points:[CGPoint(x:35,y:30)],text:tool == .text ? "Aa" : "")
        let box = view.selectionBox(mark)
        let p = box.position(.resize(1,0))
        var larger = box.dragging(.resize(1,0),from:p,to:CGPoint(x:p.x+12,y:p.y),snap:false,in:size)
        precondition(abs(larger.bounds.width - mark.bounds.width - 12) < 0.001)
        precondition(larger.bounds.height == mark.bounds.height)
        larger.rotationDegrees = 32
        precondition(larger.hit(larger.bounds.center,tolerance:2))
        pad.commit(larger)
    }
    let restored = Pad(pad.store)
    precondition(restored.board == pad.board)
    try pad.publish(to:peer,note:"transform",original:false)
    let content = try client.call("get_request",["requestId":pad.requests[0].id.uuidString])
    let meta = try JSONSerialization.jsonObject(with:Data((content[0]["text"] as! String).utf8)) as! JSON
    let marks = meta["marks"] as! [JSON]
    let corners = marks[0]["corners"] as! [[Double]]
    precondition(abs(corners[0][0]-110) < 0.001 && abs(corners[0][1]-30) < 0.001)
    let exported = NSBitmapImageRep(data:Data(base64Encoded:content[1]["data"] as! String)!)!
    precondition(exported.colorAt(x:110,y:60)!.greenComponent < 0.3)
    precondition(exported.colorAt(x:120,y:60)!.greenComponent > 0.9)
    print("PASS  9 handles + rotation, 5 angles, image edges, pen, text, undo, save, PNG and MCP geometry")
}

func testInlineText(_ pad: Pad, png: Data) throws {
    _ = NSApplication.shared
    try pad.open(png)
    let window = NSWindow(contentRect:CGRect(x:0,y:0,width:472,height:304),
                          styleMask:.borderless,backing:.buffered,defer:false)
    let canvas = DrawingView(pad)
    window.contentView = canvas
    func edit(_ p: CGPoint, clicks: Int = 1) -> NSTextView {
        canvas.beginDrag(at:p,clickCount:clicks)
        canvas.finishDrag()
        let editor = pad.textField!.currentEditor() as! NSTextView
        precondition(window.firstResponder === editor)
        return editor
    }
    let enter = #selector(NSResponder.insertNewline(_:))
    let escape = #selector(NSResponder.cancelOperation(_:))
    pad.tool = .text
    let savedTextSize = pad.textSize
    let savedWeight = pad.weight
    defer { pad.textSize = savedTextSize }
    pad.setSize(30,text:true)
    precondition(AnnotationStyle(pad).matches(30,text:true) && !AnnotationStyle(pad).hasLines)
    precondition(pad.weight == savedWeight && pad.past.isEmpty)
    let editor = edit(CGPoint(x:40,y:30))
    precondition(abs(pad.textField!.mark.width*5.5*canvas.fitScale-30) < 0.01)
    editor.insertText("AV ",replacementRange:editor.selectedRange())
    editor.setMarkedText("みぎ",selectedRange:NSRange(location:2,length:0),
                         replacementRange:editor.selectedRange())
    precondition(editor.hasMarkedText() && pad.board!.marks.isEmpty && pad.past.isEmpty)
    precondition(!pad.textField!.control(pad.textField!,textView:editor,doCommandBy:enter))
    editor.insertText("右へ",replacementRange:editor.markedRange())
    editor.doCommand(by:enter)
    let original = pad.board!.marks[0]
    precondition(original.text == "AV 右へ" && pad.textField == nil && pad.past.count == 1)
    pad.tool = .select
    let editing = edit(original.bounds.center,clicks:2)
    editing.insertText("変更",replacementRange:editing.selectedRange())
    editing.doCommand(by:escape)
    precondition(pad.board!.marks == [original] && pad.textField == nil && pad.past.count == 1)
    let change = edit(original.bounds.center,clicks:2)
    change.insertText("修正",replacementRange:change.selectedRange())
    window.makeFirstResponder(canvas)
    precondition(pad.board!.marks[0].text == "修正" && pad.board!.marks[0].id == original.id)
    pad.undo()
    precondition(pad.board!.marks == [original])
    pad.tool = .text
    edit(CGPoint(x:12,y:10)).doCommand(by:enter)
    precondition(pad.board!.marks == [original] && pad.textField == nil)
    let edge = edit(CGPoint(x:198,y:119))
    edge.insertText("ここを修正",replacementRange:edge.selectedRange())
    try pad.open(png)
    precondition(pad.textField == nil && pad.board!.marks.isEmpty)
    let saved = pad.recent[1].marks.last!
    precondition(saved.text == "ここを修正" && saved.imageBounds.maxX <= 200.01 && saved.imageBounds.maxY <= 120.01)
    print("PASS  inline text, marked input, commit, cancel, focus loss, undo, image edges and switching")
}

func testEditing(_ pad: Pad, png: Data) throws {
    try pad.open(png)
    let canvas = DrawingView(pad)
    canvas.frame = CGRect(x:0,y:0,width:472,height:304)
    let focus = CGPoint(x:142,y:110)
    let x = (focus.x-canvas.paper.minX)/canvas.scale
    let y = (focus.y-canvas.paper.minY)/canvas.scale
    canvas.zoomBy(2,around:focus)
    precondition(canvas.scale == 4 && canvas.paper.minX+x*canvas.scale == focus.x && canvas.paper.minY+y*canvas.scale == focus.y)
    let old = canvas.paper.origin
    canvas.panBy(22,10)
    precondition(canvas.paper.minX == old.x+22 && canvas.paper.minY == old.y+10)
    canvas.panBy(10000,-10000)
    precondition(canvas.paper.intersects(canvas.bounds))
    canvas.resetViewport()
    precondition(canvas.pan == .zero && canvas.scale == 2 && pad.past.isEmpty)
    let box = Mark(tool:.rectangle,color:"FF0000",width:2,points:[CGPoint(x:20,y:10),CGPoint(x:60,y:45)])
    let line = Mark(tool:.arrow,color:"F43F38",width:2,points:[CGPoint(x:110,y:60),CGPoint(x:160,y:60)])
    let title = Mark(tool:.text,color:"207BEE",width:3,points:[CGPoint(x:35,y:82)],text:"メモ")
    pad.apply([box,line,title])
    pad.tool = .select
    canvas.beginDrag(at:.zero)
    canvas.drag(to:CGPoint(x:180,y:70),snap:false)
    canvas.finishDrag()
    precondition(pad.selectedMarks == [box,line])
    canvas.beginDrag(at:line.bounds.center,extending:true)
    canvas.finishDrag()
    precondition(pad.selectedMark == box)
    canvas.beginDrag(at:line.bounds.center,extending:true)
    canvas.finishDrag()
    precondition(pad.selectedMarks == [box,line])
    canvas.beginDrag(at:box.bounds.center)
    canvas.drag(to:CGPoint(x:190,y:40),snap:false)
    canvas.finishDrag()
    precondition(pad.selectedMarks[0].bounds.minX == 60 && pad.selectedMarks[1].bounds.maxX == 200)
    pad.undo()
    precondition(pad.selectedMarks == [box,line])
    canvas.beginDrag(at:.zero)
    canvas.drag(to:CGPoint(x:10,y:10),snap:false)
    canvas.cancelOperation(nil)
    precondition(pad.selectedMarks == [box,line])
    precondition(AnnotationStyle(pad).color == nil)
    pad.setColor("207BEE")
    precondition(pad.selectedMarks.allSatisfy { $0.color == "207BEE" })
    canvas.zoomBy(3)
    pad.setSize(7,text:false)
    precondition(pad.selectedMarks.allSatisfy { $0.width == 3.5 })
    precondition(AnnotationStyle(pad).color == "207BEE" && AnnotationStyle(pad).matches(7,text:false))
    pad.selectAllMarks()
    pad.setSize(30,text:true)
    precondition(abs(pad.selectedMarks.last!.width*5.5-15) < 0.01 && pad.selectedMarks.first!.width == 3.5)
    let style = AnnotationStyle(pad)
    precondition(style.hasLines && style.hasText && style.color == "207BEE")
    precondition(style.matches(7,text:false) && style.matches(30,text:true))
    let snapshot = pad.selectedMarks
    pad.annotationPicker = .size
    canvas.cancelOperation(nil)
    precondition(pad.annotationPicker == nil && pad.selectedMarks == snapshot)
    let oldIDs = pad.selectedIDs
    canvas.beginDrag(at:line.bounds.center,duplicate:true)
    canvas.drag(to:CGPoint(x:150,y:62),snap:false)
    canvas.finishDrag()
    precondition(pad.board!.marks.count == 6 && oldIDs.isDisjoint(with:pad.selectedIDs))
    pad.undo()
    precondition(pad.board!.marks == snapshot && pad.selectedIDs.isEmpty)
    let menu = canvas.annotationMenu(at:line.bounds.center)
    precondition(pad.selectedMark?.id == line.id && menu.item(withTitle:"向きを反転") != nil)
    menu.performActionForItem(at:menu.indexOfItem(withTitle:"複製"))
    precondition(pad.board!.marks.count == 4 && pad.selectedMark?.id != line.id)
    pad.arrange(front:false)
    precondition(pad.board!.marks.first == pad.selectedMark)
    pad.selectAllMarks()
    pad.deleteSelected()
    precondition(pad.board!.marks.isEmpty)
    pad.undo()
    precondition(pad.board!.marks.count == 4)
    let overlay = try Drawing.export(nil,board:pad.board!)
    let rep = NSBitmapImageRep(data:overlay)!
    precondition(rep.colorAt(x:0,y:0)!.alphaComponent == 0 && rep.colorAt(x:120,y:60)!.alphaComponent > 0.9)
    try pad.open(png)
    precondition(canvas.zoom == 1 && canvas.pan == .zero && pad.selectedIDs.isEmpty)
    pad.insertCopies(snapshot,at:CGPoint(x:1,y:1))
    precondition(pad.selectedMarks.count == 3 && pad.selectedMarks.extent.minX >= 0 && pad.selectedMarks.extent.minY >= 0)
    pad.insertCopies([line])
    let first = pad.selectedMark!
    pad.insertCopies([line])
    precondition(first.points != pad.selectedMark!.points)
    canvas.beginDrag(at:pad.selectedMark!.points[0],extending:true)
    canvas.drag(to:CGPoint(x:32,y:67),snap:true)
    canvas.finishDrag()
    precondition(pad.selectedMark!.points[0].y == pad.selectedMark!.points[1].y)
    print("PASS  zoom anchor, pan, marquee, Shift selection, group movement, styles, duplication, menu, order, transparency")
}

func testHistory(_ pad: Pad, png: Data) throws {
    try pad.open(png)
    let older = pad.board!
    try pad.open(png,source:UUID())
    let newer = pad.board!
    let order = pad.recent.map(\.id)
    try pad.show(older)
    let mark = Mark(tool:.line,color:"FF0000",width:3,points:[.zero,CGPoint(x:40,y:30)])
    pad.commit(mark)
    pad.selection = mark.id
    try pad.show(older)
    precondition(pad.selectedMark == mark && pad.past.count == 1)
    precondition(pad.recent.map(\.id) == order && pad.recent[0] == newer)
    precondition(pad.recent[1] == pad.board && pad.board?.marks == [mark])
    let reopened = Pad(pad.store)
    precondition(reopened.board == pad.board && reopened.recent.count == order.count)
    precondition(reopened.recent.map(\.id) == order && reopened.recent[0] == newer)
    try pad.show(newer)
    precondition(pad.selection == nil && pad.board == newer)
    try pad.show(older)
    precondition(pad.board?.marks == [mark] && pad.recent.map(\.id) == order)
    print("PASS  stable sidebar order, same-board undo, edits on older images, session restore")
}

func testRemoval(_ pad: Pad, png: Data, client: Client, peer: Peer) throws {
    let store = pad.store
    let fm = FileManager.default
    func exists(_ url: URL) -> Bool { fm.fileExists(atPath:url.path) }
    let source = store.root.child("source.png")
    try png.write(to:source)
    pad.read(source)
    try pad.publish(to:peer,note:"削除対象",original:true)
    let original = pad.board!
    let shared = pad.requests.first { $0.boardID == original.id }!
    let interrupted = store.folder(UUID())
    try fm.createDirectory(at:interrupted,withIntermediateDirectories:false)
    try interrupted.child("board.json").save(original)
    let args = ["requestId":shared.id.uuidString]
    try client.call("get_request",args)
    try client.call("add_result",["requestId":shared.id.uuidString,"resultId":"reply","pngBase64":png.base64EncodedString()])
    try pad.result(shared)
    let response = pad.board!
    let mark = Mark(tool:.line,color:"FF0000",width:2,points:[.zero,CGPoint(x:20,y:30)])
    pad.commit(mark)
    pad.selection = mark.id
    try pad.removeHistory(.one(original.id))
    precondition(!exists(interrupted))
    precondition(!exists(store.asset(original.placement.asset)) && !exists(store.folder(shared.id)))
    precondition(pad.board?.id == response.id && pad.selectedMark == mark && pad.past.count == 1)
    precondition(exists(store.asset(response.placement.asset)) && exists(source))
    try client.call("get_request",args,denied:true)
    try client.call("add_result",["requestId":shared.id.uuidString,"resultId":"late"],denied:true)
    precondition(Pad(store).board == pad.board && !Pad(store).recent.contains { $0.id == original.id })

    try pad.publish(to:peer,note:"返信元",original:false)
    let next = pad.requests.first { $0.boardID == response.id }!
    try client.call("get_request",["requestId":next.id.uuidString])
    try client.call("add_result",["requestId":next.id.uuidString,"resultId":"reply2","pngBase64":png.base64EncodedString()])
    try pad.result(next)
    let child = pad.board!
    try pad.removeHistory(.one(child.id))
    precondition(!exists(store.asset(child.placement.asset)) && !exists(store.folder(next.id)))
    precondition(pad.board?.id == response.id && pad.past.isEmpty && pad.selectedIDs.isEmpty)

    let orphan = store.asset(UUID())
    try png.write(to:orphan)
    let other = store.assets.child("keep.png")
    try png.write(to:other)
    try pad.removeHistory(.all)
    precondition(pad.image == nil && pad.board == nil && pad.recent.isEmpty && pad.requests.isEmpty)
    precondition(!exists(orphan) && !exists(store.asset(response.placement.asset)) && exists(other) && exists(source))
    precondition(!store.hasPendingRemoval && store.mcpEnabled && Pad(store).recent.isEmpty)
    let empty = try client.call("list_shared_requests")
    precondition(empty[0]["text"] as? String == "[]")
    try pad.open(png)
    try pad.removeHistory(.one(pad.board!.id))
    precondition(pad.board == nil && Pad(store).board == nil)

    // Re-open on either side of the atomic history write. Only a committed deletion should be retried.
    try pad.open(png)
    let last = pad.board!
    let journal = store.root.child("pending-removal.json")
    let plan: [String:[UUID]] = ["boards":[last.id],"assets":[last.placement.asset],"requests":[UUID()]]
    try journal.save(plan)
    try client.call("list_shared_requests",denied:true)
    precondition(Pad(store).board == last && exists(store.asset(last.placement.asset)) && !store.hasPendingRemoval)
    try journal.save(plan)
    try store.history.save([Board]())
    precondition(Pad(store).board == nil && !exists(store.asset(last.placement.asset)) && !store.hasPendingRemoval)
    print("PASS  delete current, other, reply and all, local files, MCP isolation, late response, restore, crash recovery")
}

func testBoardCompatibility(_ png: Data) throws {
    let fixture = try Data(contentsOf:URL(fileURLWithPath:"Tests/Fixtures/board-v1.json"))
    let first = try JSONSerialization.jsonObject(with:fixture) as! JSON
    let snapshot = try JSONDecoder().decode(Board.self,from:fixture)
    let encoded = try JSONEncoder().encode(snapshot)
    let output = try JSONSerialization.jsonObject(with:encoded) as! NSDictionary
    precondition(output == first as NSDictionary)
    precondition(snapshot.placement.marks.first?.points.last == CGPoint(x:95,y:47))
    precondition(snapshot.placement.marks.last?.stretch == CGSize(width:1.25,height:1))

    let fm = FileManager.default
    let root = fm.temporaryDirectory.child("BoardTest-" + UUID().uuidString)
    defer { try? fm.removeItem(at:root) }
    let store = try Store(root:root)
    let image = store.asset(snapshot.placement.asset)
    try png.write(to:image)
    var second = first
    second["id"] = UUID().uuidString
    second["marks"] = []
    second["sourceRequest"] = nil
    let original = try JSONSerialization.data(withJSONObject:[first,second],options:.prettyPrinted)
    try original.write(to:store.history)
    let pad = Pad(store)
    let afterLaunch = try Data(contentsOf:store.history)
    precondition(original == afterLaunch && pad.board == snapshot)
    precondition(pad.board?.createdAt == nil && pad.board?.updatedAt == nil)
    precondition(pad.recent[1].placement.id != snapshot.placement.id)
    pad.commit(Mark(tool:.line,color:"FF0000",width:2,points:[.zero,CGPoint(x:10,y:15)]))
    let reopened = Pad(store)
    precondition(reopened.board?.placement.id == snapshot.placement.id && reopened.board?.revision == 8)
    precondition(reopened.board?.createdAt == nil && reopened.board?.updatedAt != nil)
    precondition(reopened.board?.marks.count == 3 && reopened.recent[1].marks.isEmpty)
    try reopened.removeHistory(.one(snapshot.id))
    precondition(fm.fileExists(atPath:image.path) && Pad(store).board == reopened.recent.first)
    try reopened.removeHistory(.all)
    precondition(!fm.fileExists(atPath:image.path))

    second["schemaVersion"] = 999
    for data in [try JSONSerialization.data(withJSONObject:[first,second]),Data("[".utf8)] {
        try data.write(to:store.history)
        let locked = Pad(store)
        precondition(locked.failure != nil && locked.board == nil)
        do { try locked.open(png); preconditionFailure("Imported into unreadable history") } catch is PadError {}
        do { try locked.removeHistory(.all); preconditionFailure("Deleted unreadable history") } catch is PadError {}
        let after = try Data(contentsOf:store.history)
        let files = try fm.contentsOfDirectory(atPath:store.assets.path)
        precondition(after == data && files.isEmpty)
    }
    print("PASS  v1 fixture, snapshot and placement identity, shared asset lifetime, unknown and corrupt history")
}

func test() throws {
    testGuide()
    let root = FileManager.default.temporaryDirectory.child("PadTest-"+UUID().uuidString)
    let store = try Store(root:root)
    defer { try? FileManager.default.removeItem(at:root) }
    let pad = Pad(store)
    let client = try Client(root)
    defer { client.stop() }
    pad.refresh()
    precondition(!pad.mcpEnabled && pad.peers.isEmpty)
    try client.call("list_shared_requests",denied:true)
    try pad.setMCPEnabled(true)
    let reopened = try Store(root:root)
    precondition(pad.mcpEnabled && reopened.mcpEnabled && pad.peers.count == 1)
    let peer = pad.peers[0]
    let other = try Client(root)
    defer { other.stop() }
    let ctx = CGContext(data:nil,width:200,height:120,bitsPerComponent:8,bytesPerRow:800,
                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray:1,alpha:1)); ctx.fill(CGRect(x:0,y:0,width:200,height:120))
    ctx.setFillColor(CGColor(gray:0,alpha:1)); ctx.fill(CGRect(x:0,y:100,width:20,height:20))
    let png = try Raster.png(ctx.makeImage()!)
    try testBoardCompatibility(png)
    try testHistorySafety(png)
    try testToolbar(png)
    try testThumbnailLayout()
    try testHistoryActions(png)
    try testWorkOrder(png)
    try testCanvasInteraction(png)
    try testSharePanels(png)
    try testCanvasAccess(png)
    try testAccessSettings(png)
    try testCaptureRecovery(png)
    try testSample(png)
    try pad.open(png)
    let mark = Mark(tool:.rectangle,color:"FF0000",width:4,points:[CGPoint(x:40,y:20),CGPoint(x:90,y:55)])
    pad.commit(mark)
    precondition(pad.board?.marks == [mark])
    pad.undo()
    precondition(pad.board?.marks.isEmpty == true)
    pad.redo()
    let restored = Pad(store)
    precondition(restored.board == pad.board && restored.board?.marks == [mark])
    let list = try client.call("list_shared_requests")
    precondition(list[0]["text"] as? String == "[]")
    print("PASS  unshared draft, undo, redo, restore")
    try pad.publish(to:peer,note:"ここだけ",original:false)
    let r = pad.requests[0]
    let initialToken = store.requestToken
    let idle = try ConnectionState(store,lastToken:initialToken,force:false)
    precondition(initialToken != nil && idle.requests == nil && peer.serverVersion == MCP.version)
    let args = ["requestId":r.id.uuidString]
    try other.call("get_request",args,denied:true)
    try client.call("get_request",["requestId":r.id.uuidString,"image":"original"],denied:true)
    try client.call("add_result",["requestId":r.id.uuidString,"resultId":"first"],denied:true)
    pad.undo()
    try pad.open(png)
    let second = pad.board!
    let content = try client.call("get_request",args)
    let changed = try ConnectionState(store,lastToken:initialToken,force:false)
    precondition(changed.requests?.first?.fetched == true && changed.token != initialToken)
    let meta = try JSONSerialization.jsonObject(with:Data((content[0]["text"] as! String).utf8)) as! JSON
    precondition(meta["note"] as? String == "ここだけ" && (meta["marks"] as? [JSON])?.count == 1)
    let result = Data(base64Encoded:content[1]["data"] as! String)!
    let rep = NSBitmapImageRep(data:result)!
    precondition(rep.pixelsWide == 200 && rep.pixelsHigh == 120)
    func color(_ x:Int,_ y:Int) -> NSColor { rep.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)! }
    precondition(color(5,5).redComponent < 0.1 && color(5,115).redComponent > 0.9,"original inverted")
    precondition(color(40,35).greenComponent < 0.3 && color(40,35).redComponent > 0.85,"rectangle not at declared pixel")
    precondition(color(40,85).greenComponent > 0.9,"marks inverted")
    print("PASS  stdio sessions, explicit scope, frozen snapshot, pixel orientation")
    let reply = ["requestId":r.id.uuidString,"resultId":"first"]
    let path = URL(fileURLWithPath:meta["returnPath"] as! String)
    try Data("bad png".utf8).write(to:path)
    try client.call("add_result",reply,denied:true)
    try png.write(to:path,options:.atomic)
    try client.call("add_result",reply)
    try client.call("add_result",reply)
    try client.call("add_result",["requestId":r.id.uuidString,"resultId":"duplicate"],denied:true)
    pad.pollConnections()
    let limit = Date().addingTimeInterval(3)
    while pad.unseen == 0 && Date() < limit {
        RunLoop.current.run(until:Date().addingTimeInterval(0.01))
    }
    precondition(pad.board == second && pad.unseen == 1)
    try pad.result(r)
    precondition(pad.board?.sourceRequest == r.id)
    pad.pollConnections()
    try pad.revoke(r)
    RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    precondition(pad.requests.first?.revoked == true)
    print("PASS  unchanged signal, live fetch and result, background poll and revoke ordering")
    try client.call("get_request",args,denied:true)
    try client.call("add_result",reply,denied:true)
    try pad.publish(to:peer,note:"test",original:true)
    let id = pad.requests[0].id.uuidString
    try client.call("get_request",["requestId":id,"image":"original"])
    try client.call("add_result",["requestId":id,"resultId":"second","pngBase64":png.base64EncodedString()])
    print("PASS  bad response retry, idempotency, late reply, revoke, original opt-in, base64")
    try testSegments(pad,png:png)
    try testCurvedArrows(pad,png:png,peer:peer,client:client)
    try testBoxes(pad,png:png,peer:peer,client:client)
    let latest = pad.requests[0]
    try pad.setMCPEnabled(false)
    precondition(!reopened.mcpEnabled && pad.peers.isEmpty)
    precondition(pad.requests.allSatisfy { $0.revoked })
    try client.call("list_shared_requests",denied:true)
    try client.call("get_request",["requestId":latest.id.uuidString],denied:true)
    try client.call("add_result",["requestId":latest.id.uuidString,"resultId":"off","pngBase64":png.base64EncodedString()],denied:true)
    do {
        try pad.publish(to:peer,note:"blocked",original:false)
        preconditionFailure("Publishing must be blocked while off")
    } catch is PadError {}
    try pad.setMCPEnabled(true)
    try client.call("get_request",["requestId":latest.id.uuidString],denied:true)
    let empty = try client.call("list_shared_requests")
    precondition(empty[0]["text"] as? String == "[]")
    try pad.publish(to:peer,note:"new share",original:false)
    try client.call("get_request",["requestId":pad.requests[0].id.uuidString])
    print("PASS  opt in, persistence, live off, revoke, explicit re-share")
    try testHistory(pad,png:png)
    try testInlineText(pad,png:png)
    try testEditing(pad,png:png)
    try testRemoval(pad,png:png,client:client,peer:peer)
}

do { try test() } catch { print(error); exit(1) }
