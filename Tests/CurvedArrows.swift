import AppKit

func testCurvedArrows(_ pad: Pad, png: Data, peer: Peer, client: Client) throws {
    try pad.open(png)
    let view = DrawingView(pad)
    view.frame = CGRect(x:0,y:0,width:472,height:304)
    let a = CGPoint(x:20,y:40), b = CGPoint(x:180,y:40)
    let middle = CGPoint(x:100,y:40), apex = CGPoint(x:100,y:80)
    let arrow = Mark(tool:.arrow,color:"F43F38",width:3,points:[a,b])
    pad.tool = .select
    pad.commit(arrow)
    pad.selection = arrow.id
    precondition(arrow.bendHandle(scale:0.15) == nil)
    precondition(view.target(at:middle) == .bend)
    let initial = pad.past.count
    view.beginDrag(at:CGPoint(x:102,y:41))
    view.drag(to:CGPoint(x:115,y:61),snap:false)
    view.drag(to:CGPoint(x:102,y:81),snap:false)
    precondition(pad.past.count == initial && pad.selectedMark == arrow)
    view.finishDrag()
    let curved = pad.selectedMark!
    precondition(curved.points == [a,b] && curved.bend == 0.25 && pad.past.count == initial+1)
    precondition(curved.bendHandle(scale:view.scale) == apex)
    precondition(curved.arrowControl == CGPoint(x:100,y:120))
    precondition(view.target(at:middle) == .empty && view.target(at:apex) == .bend)
    precondition(view.target(at:a) == .endpoint(0) && view.target(at:b) == .endpoint(1))
    precondition(curved.arrowWings.allSatisfy { $0.y > b.y && curved.hit($0,tolerance:1) })
    let area = CGRect(x:90,y:70,width:20,height:20)
    precondition(curved.intersectsMarquee(area,tolerance:0))
    precondition(!curved.intersectsMarquee(area.offsetBy(dx:0,dy:-40),tolerance:0))
    pad.selection = nil
    precondition(view.target(at:apex) == .body(arrow.id))
    precondition(view.target(at:area.origin) == .empty)
    view.beginDrag(at:area.origin)
    view.drag(to:area.corners[2],snap:false)
    view.finishDrag()
    precondition(pad.selectedMark == curved)
    precondition(Pad(pad.store).board == pad.board)
    pad.undo()
    precondition(pad.selectedMark == arrow)
    pad.redo()
    view.beginDrag(at:apex)
    view.drag(to:CGPoint(x:100,y:-200),snap:false)
    precondition(abs(view.preview!.imageBounds.minY) < 0.001)
    view.cancelOperation(nil)
    view.finishDrag()
    precondition(pad.selectedMark == curved)
    pad.reverseArrow()
    precondition(pad.selectedMark?.points == [b,a] && pad.selectedMark?.arrowControl == curved.arrowControl)
    pad.undo()
    view.beginDrag(at:apex,clickCount:2)
    view.finishDrag()
    precondition(pad.selectedMark == arrow)
    pad.undo()
    view.beginDrag(at:apex)
    view.drag(to:CGPoint(x:100,y:41),snap:false)
    view.finishDrag()
    precondition(pad.selectedMark == arrow)
    pad.undo()
    pad.toggleArrow()
    precondition(pad.selectedMark?.tool == .line && pad.selectedMark?.bend == nil)
    pad.undo()
    view.beginDrag(at:b)
    view.drag(to:CGPoint(x:160,y:40),snap:false)
    view.finishDrag()
    precondition(pad.selectedMark?.bend == 0.25 && pad.selectedMark?.points[0] == a)
    pad.undo()
    // Exercise both clipboard representations without requiring a pasteboard
    // service in a headless test run.
    let data = try JSONEncoder().encode(pad.selectedMarks)
    let pasted = try JSONDecoder().decode([Mark].self,from:data)
    let transparent = try Drawing.export(nil,board:pad.board!)
    let sticker = NSBitmapImageRep(data:transparent)!
    precondition(sticker.colorAt(x:100,y:80)!.alphaComponent > 0.9)
    precondition(sticker.colorAt(x:100,y:40)!.alphaComponent < 0.1)
    pad.insertCopies(pasted)
    precondition(pad.selectedMark?.bend == 0.25 && pad.selectedMark?.id != arrow.id)
    pad.undo()
    precondition(pad.board?.marks == [curved])
    var broken = curved
    broken.bend = 1.1
    precondition(!broken.validForDrawing)
    broken.bend = 0.25
    broken.tool = .line
    precondition(!broken.validForDrawing)
    print("PASS  bend grip, curve hit testing, marquee, edges, edits, copy, undo and persistence")

    try pad.publish(to:peer,note:"curve",original:false)
    let request = pad.requests[0]
    pad.apply([arrow])
    let content = try client.call("get_request",["requestId":request.id.uuidString])
    let meta = try JSONSerialization.jsonObject(with:Data((content[0]["text"] as! String).utf8)) as! JSON
    let mark = (meta["marks"] as! [JSON])[0]
    precondition(mark["points"] as? [[Double]] == [[20,40],[180,40]])
    precondition(mark["controlPoint"] as? [Double] == [100,120])
    let result = NSBitmapImageRep(data:Data(base64Encoded:content[1]["data"] as! String)!)!
    precondition(result.colorAt(x:100,y:80)!.greenComponent < 0.4)
    precondition(result.colorAt(x:100,y:40)!.greenComponent > 0.9)
    print("PASS  MCP preserves curved arrow pixels, start, end and quadratic control in a frozen share")
}
