import AppKit

// Use a temporary document and local view to test interaction before installing
// a signed build. This test never observes or clicks the user's desktop.
func testCanvasInteraction(_ png: Data) throws {
    let root = FileManager.default.temporaryDirectory.child("CanvasInteraction-" + UUID().uuidString)
    let original = UserDefaults.standard.object(forKey:"tool")
    defer {
        UserDefaults.standard.set(original,forKey:"tool")
        try? FileManager.default.removeItem(at:root)
    }
    let pad = Pad(try Store(root:root))
    try pad.open(png)
    let view = DrawingView(pad)
    let window = NSWindow(contentRect:CGRect(x:0,y:0,width:472,height:304),
                          styleMask:.borderless,backing:.buffered,defer:false)
    window.contentView = view
    pad.tool = .select
    let size = pad.board!.size
    precondition(size == CGSize(width:200,height:120) && view.scale == 2)
    let rect = Mark(tool:.rectangle,color:"F43F38",width:2,
                    points:[CGPoint(x:50,y:35),CGPoint(x:115,y:75)])
    let axis = SelectionCursor.axis
    precondition(axis(1,0,0) == 0 && axis(1,1,0) == 1 && axis(0,1,0) == 2 && axis(-1,1,0) == 3)
    precondition(axis(0,-1,.pi/4) == 3 && axis(-1,-1,.pi/2) == 3)
    precondition(axis(1,0,-0.45) == 3 && axis(-1,0,-0.35) == 0)
    func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x-b.x,a.y-b.y) < 1e-5 }
    func moved(_ point: CGPoint,_ dx: CGFloat,_ dy: CGFloat) -> CGPoint {
        CGPoint(x:point.x+dx,y:point.y+dy)
    }
    func pointer(_ point: CGPoint, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        let local = CGPoint(x:view.paper.minX+point.x*view.scale,y:view.paper.minY+point.y*view.scale)
        return NSEvent.mouseEvent(with:.mouseMoved,location:view.convert(local,to:nil),modifierFlags:flags,
                                  timestamp:0,windowNumber:window.windowNumber,context:nil,
                                  eventNumber:0,clickCount:0,pressure:0)!
    }
    for zoom: CGFloat in [0.25,1,4] {
        view.zoom = zoom
        for degrees: CGFloat in [0,39,90,170,-124] {
            var rotated = rect
            rotated.rotationDegrees = degrees
            pad.apply([rotated])
            pad.selection = rect.id
            let box = view.selectionBox(rotated)
            for handle in BoxHandle.all {
                let grip = box.position(handle)
                precondition(view.target(at:grip) == .box(handle))
            }
            for x in [-1,1] {
                for y in [-1,1] {
                    let corner = box.position(.resize(x,y))
                    func along(_ distance: CGFloat) -> CGPoint {
                        moved(corner,CGFloat(x)*distance/view.scale,CGFloat(y)*distance/view.scale)
                            .rotated(rotated.angle,around:corner)
                    }
                    precondition(view.target(at:along(5)) == .box(.resize(x,y)))
                    precondition(view.target(at:along(10)) == .box(.rotate))
                    precondition(view.target(at:along(16)) == .empty)
                }
            }
        }
    }
    view.zoom = 1
    pad.apply([rect])
    pad.selection = rect.id
    let base = view.selectionBox(rect)
    let corner = base.position(.resize(1,1))
    let hover = pointer(corner)
    view.mouseMoved(with:hover)
    precondition(view.hoverTarget == .box(.resize(1,1)))
    view.mouseExited(with:hover)
    precondition(view.hoverTarget == .empty)
    let arc = moved(corner,5,5)
    view.mouseMoved(with:pointer(arc))
    precondition(view.hoverTarget == .box(.rotate) && NSCursor.current === SelectionCursor.rotate)
    view.mouseMoved(with:pointer(base.frame.center))
    precondition(view.hoverTarget == .box(.move) && NSCursor.current === SelectionCursor.move)
    view.mouseMoved(with:pointer(base.frame.center,.option))
    precondition(NSCursor.current === NSCursor.dragCopy)
    let before = pad.past.count
    view.beginDrag(at:corner)
    view.drag(to:moved(corner,0.5,0.5),snap:false)
    view.finishDrag()
    precondition(pad.past.count == before && pad.selectedMark == rect)
    view.beginDrag(at:arc)
    view.drag(to:arc.rotated(.pi/2,around:base.frame.center),snap:true)
    precondition(abs(view.preview!.rotationDegrees!-90) < 1e-5)
    view.cancelOperation(nil)
    precondition(pad.selectedMark == rect && pad.past.count == before)
    view.beginDrag(at:corner,duplicate:true)
    view.drag(to:moved(corner,7,3),snap:false,centered:true)
    precondition(view.preview!.bounds.size == CGSize(width:79,height:46))
    precondition(near(view.preview!.bounds.center,rect.bounds.center))
    view.drag(to:moved(corner,7,3),snap:true,centered:true)
    precondition(abs(view.preview!.bounds.width/view.preview!.bounds.height-65.0/40) < 1e-6)
    view.drag(to:moved(corner,7,3),snap:false,centered:false)
    precondition(view.preview!.bounds.origin == rect.bounds.origin)
    view.finishDrag()
    precondition(pad.past.count == before+1 && pad.board!.marks.count == 1)
    pad.undo()
    let origin = rect.bounds.center
    view.beginDrag(at:origin,extending:true)
    view.drag(to:moved(origin,18,8),snap:true)
    view.finishDrag()
    precondition(pad.selectedMark?.bounds.center == moved(origin,18,0))
    pad.undo()
    let dot = Mark(tool:.pen,color:"207BEE",width:2,points:[CGPoint(x:97,y:0)])
    pad.apply([dot])
    pad.selection = dot.id
    let stamp = view.selectionBox(dot)
    let rotate = stamp.position(.rotate)
    precondition(rotate.y > stamp.frame.maxY)
    for handle in BoxHandle.all {
        let grip = stamp.position(handle)
        precondition(view.target(at:grip) == .box(handle))
        if handle != .rotate { precondition(hypot(grip.x-rotate.x,grip.y-rotate.y)*view.scale >= 20) }
    }
    print("PASS  pointer targets at 3 zoom levels and 5 angles, outer rotation, hover, slop, Shift, Option, tiny grips")

    let line = Mark(tool:.arrow,color:"207BEE",width:2,points:[CGPoint(x:42,y:38),CGPoint(x:104,y:84)])
    let pen = Mark(tool:.pen,color:"202124",width:2,points:[CGPoint(x:44,y:31),CGPoint(x:50,y:85),CGPoint(x:93,y:86)])
    let text = Mark(tool:.text,color:"1463D6",width:2,points:[CGPoint(x:94,y:47)],text:"文字",rotationDegrees:22)
    let empty = CGRect(x:83,y:34,width:6,height:6)
    precondition(!line.intersectsMarquee(empty,tolerance:0.5))
    precondition(!pen.intersectsMarquee(empty,tolerance:0.5))
    precondition(line.intersectsMarquee(CGRect(x:69,y:58,width:6,height:6),tolerance:0.5))
    precondition(pen.intersectsMarquee(CGRect(x:64,y:83,width:6,height:6),tolerance:0.5))
    precondition(!text.intersectsMarquee(CGRect(origin:text.imageBounds.origin,size:CGSize(width:1,height:1)),tolerance:0.5))
    precondition(text.intersectsMarquee(CGRect(origin:text.bounds.center,size:CGSize(width:1,height:1)),tolerance:0.5))
    pad.apply([pen])
    pad.selection = nil
    view.beginDrag(at:empty.origin)
    view.drag(to:empty.corners[2],snap:false)
    view.finishDrag()
    precondition(pad.selectedIDs.isEmpty)
    pad.selection = pen.id
    precondition(view.target(at:empty.center) == .body(pen.id))
    view.beginDrag(at:empty.center)
    view.drag(to:moved(empty.center,4,0),snap:false)
    view.finishDrag()
    precondition(near(pad.selectedMark!.bounds.center,moved(pen.bounds.center,4,0)))
    pad.undo()
    pad.apply([line])
    pad.selection = line.id
    precondition(view.target(at:line.points[0]) == .endpoint(0))
    precondition(view.target(at:line.points[1]) == .endpoint(1))
    view.mouseMoved(with:pointer(line.points[1]))
    precondition(view.hoverTarget == .endpoint(1) && NSCursor.current === NSCursor.crosshair)
    precondition(view.target(at:line.bounds.center) == .bend)
    view.mouseMoved(with:pointer(line.bounds.center))
    precondition(view.hoverTarget == .bend && NSCursor.current === NSCursor.crosshair)
    let shaft = CGPoint(x:(line.points[0].x+line.bounds.midX)/2,y:(line.points[0].y+line.bounds.midY)/2)
    precondition(view.target(at:shaft) == .body(line.id))
    print("PASS  precise marquee intersections, blank pen interior, endpoint hover and line body")

    let items = [rect,line,pen,text]
    pad.apply(items)
    pad.selectAllMarks()
    let group = view.groupBox(items)!
    let groupOrigin = group.mark.bounds.center
    let history = pad.past.count
    for handle in group.handles {
        precondition(view.target(at:group.position(handle)) == .box(handle))
    }
    let groupCorner = group.position(.resize(1,1))
    view.beginDrag(at:groupCorner,duplicate:true)
    view.drag(to:moved(groupCorner,8,5),snap:false,centered:true)
    precondition(pad.board!.marks == items)
    view.finishDrag()
    let resized = pad.selectedMarks
    let factor = resized[0].bounds.width / rect.bounds.width
    precondition(factor > 1 && resized.map(\.id) == items.map(\.id))
    for (changed,item) in zip(resized,items) {
        precondition(changed.validForDrawing && abs(changed.bounds.height/item.bounds.height-factor) < 1e-4)
        precondition(near(changed.bounds.center,moved(groupOrigin,(item.bounds.midX-groupOrigin.x)*factor,
                                                    (item.bounds.midY-groupOrigin.y)*factor)))
    }
    pad.undo()
    precondition(pad.selectedMarks == items)
    let grip = group.position(.rotate)
    let destination = grip.rotated(.pi/2,around:groupOrigin)
    view.beginDrag(at:grip)
    view.drag(to:destination,snap:true)
    view.cancelOperation(nil)
    precondition(pad.selectedMarks == items && pad.past.count == history)
    view.beginDrag(at:grip)
    view.drag(to:destination,snap:true)
    view.finishDrag()
    let rotated = pad.selectedMarks
    precondition(rotated.count == 4 && pad.past.count == history+1)
    for (turned,item) in zip(rotated,items) {
        precondition(turned.validForDrawing)
        precondition(near(turned.bounds.center,item.bounds.center.rotated(.pi/2,around:groupOrigin)))
        if item.tool.isSegment {
            precondition(turned.angle == 0 && near(turned.points[1],line.points[1].rotated(.pi/2,around:groupOrigin)))
        } else { precondition(abs(turned.angle-item.angle - .pi/2) < 1e-5) }
    }
    pad.undo()
    precondition(pad.selectedMarks == items)
    pad.redo()
    precondition(pad.selectedMarks == rotated && Pad(pad.store).board == pad.board)
    print("PASS  shared selection frame, proportional group transform, live rotation, cancel, one undo step, restore")

    pad.selection = nil
    func checkHits() {
        let marks = pad.board!.marks
        for x in stride(from:0,through:200,by:3) {
            for y in stride(from:0,through:120,by:4) {
                let p = CGPoint(x:x,y:y)
                let hit = marks.last { $0.hit(p,tolerance:5/view.scale) }
                precondition(view.target(at:p) == (hit.map { .body($0.id) } ?? .empty))
            }
        }
    }
    checkHits()
    pad.undo()
    view.zoom = 0.5
    checkHits()
    pad.redo()
    view.zoom = 3
    checkHits()
    pad.apply([rect])
    pad.selection = rect.id
    let start = view.selectionBox(rect).position(.resize(1,1))
    precondition(view.target(at:start) == .box(.resize(1,1)))
    pad.commit(rect.offset(-32,-16))
    precondition(view.target(at:start) == .empty)
    pad.undo()
    precondition(view.target(at:start) == .box(.resize(1,1)))
    pad.selection = nil
    precondition(view.target(at:start) != .box(.resize(1,1)))
    try pad.open(png)
    precondition(view.target(at:rect.bounds.center) == .empty)
    print("PASS  cached and exact hit parity, invalidation on undo, redo, zoom, deselection and import")
}
