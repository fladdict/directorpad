import SwiftUI

extension NSColor {
    convenience init(hex: String) {
        let value = Int(hex,radix:16) ?? 0
        self.init(srgbRed: CGFloat(value >> 16)/255, green: CGFloat((value >> 8) & 255)/255,
                  blue: CGFloat(value & 255)/255, alpha:1)
    }
}

extension CGPoint {
    func clamped(to size: CGSize) -> CGPoint {
        CGPoint(x:min(max(x,0),size.width), y:min(max(y,0),size.height))
    }

    // Project onto the nearest 45° direction, then stop at the first image edge.
    func endpoint(from fixed: CGPoint, in size: CGSize, snap: Bool) -> CGPoint {
        guard snap else { return clamped(to:size) }
        let dx = x - fixed.x, dy = y - fixed.y
        let threshold = CGFloat(2).squareRoot() - 1
        if abs(dy) <= abs(dx) * threshold { return CGPoint(x:x,y:fixed.y).clamped(to:size) }
        if abs(dx) <= abs(dy) * threshold { return CGPoint(x:fixed.x,y:y).clamped(to:size) }
        let step = min((abs(dx)+abs(dy))/2,
                       dx < 0 ? fixed.x : size.width-fixed.x,
                       dy < 0 ? fixed.y : size.height-fixed.y)
        return CGPoint(x:fixed.x + (dx < 0 ? -step : step),y:fixed.y + (dy < 0 ? -step : step))
    }
}

extension Mark {
    var attributes: [NSAttributedString.Key:Any] {
        [.foregroundColor:NSColor(hex:color), .font:NSFont.systemFont(ofSize:width * 5.5,weight:.semibold)]
    }

    var baseBounds: CGRect {
        let start = points[0]
        if tool == .text { return CGRect(origin:start,size:(text as NSString).size(withAttributes:attributes)) }
        if arrowControl != nil { return segmentPath.boundingBoxOfPath }
        let rect = points.reduce(CGRect(origin:start,size:.zero)) { $0.union(CGRect(origin:$1,size:.zero)) }
        return tool == .pen ? rect.insetBy(dx:-width/2,dy:-width/2) : rect
    }

    func handle(at p: CGPoint, scale: CGFloat) -> Int? {
        guard tool.isSegment, points.count == 2 else { return nil }
        let distances = points.map { hypot(p.x-$0.x,p.y-$0.y) * scale }
        let nearest = distances[0] < distances[1] ? 0 : 1
        guard distances[nearest] <= 10 else { return nil }
        // Leave a strip in the middle of short segments for moving the whole line.
        if abs(distances[0]-distances[1]) < min(4,(distances[0]+distances[1])*0.3) { return nil }
        return nearest
    }

    func hit(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        let transform = imageTransform
        let p = point.applying(transform.inverted())
        let radius = max(tolerance, width)
        if arrowControl != nil { return strokedSegment(radius:radius).contains(p) }
        if tool == .rectangle || tool == .text || points.count == 1 {
            return baseBounds.insetBy(dx:-radius/(stretch?.width ?? 1),dy:-radius/(stretch?.height ?? 1)).contains(p)
        }
        func near(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint, _ radius: CGFloat) -> Bool {
            let x = b.x-a.x, y = b.y-a.y
            let t = min(1,max(0,((p.x-a.x)*x+(p.y-a.y)*y)/max(0.001,x*x+y*y)))
            return hypot(p.x-a.x-x*t,p.y-a.y-y*t) <= radius
        }
        if tool == .pen, stretch != nil {
            return zip(points,points.dropFirst()).contains { a,b in
                near(p,a,b,width/2) || near(point,a.applying(transform),b.applying(transform),tolerance)
            }
        }
        return zip(points,points.dropFirst()).contains { near(p,$0,$1,radius) }
            || arrowWings.contains { near(p,points[1],$0,radius) }
    }

    func draw() {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.cgContext.concatenate(imageTransform)
        let start = points[0]
        let ink = NSColor(hex:color)
        ink.set()
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = width
        switch tool {
        case .text: (text as NSString).draw(at:start, withAttributes:attributes)
        case .rectangle:
            path.appendRoundedRect(bounds,xRadius:width,yRadius:width)
        case .line, .arrow:
            path.cgPath = segmentPath
        case .pen:
            if points.count == 1 {
                NSBezierPath(ovalIn:CGRect(origin:start,size:.zero).insetBy(dx:-width/2,dy:-width/2)).fill()
            } else {
                path.move(to:start)
                for p in points.dropFirst() { path.line(to:p) }
            }
        case .select: break
        }
        path.stroke()
    }
}

enum Drawing {
    // Both on-screen and full-resolution export use a flipped, pixel-space context.
    static func paint(_ image: NSImage, marks: [Mark]) {
        let rect = CGRect(origin:.zero,size:image.size)
        NSBezierPath(rect:rect).addClip()
        image.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        marks.forEach { $0.draw() }
    }

    static func thumbnail(_ pixels: CGImage, board: Board) -> NSImage {
        let size = CGSize(width:pixels.width,height:pixels.height)
        let base = NSImage(cgImage:pixels,size:board.size)
        return NSImage(size:size,flipped:true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.scaleBy(x:size.width / board.size.width,y:size.height / board.size.height)
            paint(base,marks:board.marks)
            return true
        }
    }

    static func export(_ image: NSImage?, board: Board) throws -> Data {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:board.width,pixelsHigh:board.height,
                                         bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                         colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
              let context = NSGraphicsContext(bitmapImageRep:rep) else { throw PadError("画像を描画できません。") }
        NSGraphicsContext.saveGraphicsState()
        let cg = context.cgContext
        cg.translateBy(x:0,y:CGFloat(board.height))
        cg.scaleBy(x:1,y:-1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext:cg,flipped:true)
        if let image { paint(image,marks:board.marks) }
        else {
            cg.clear(CGRect(origin:.zero,size:board.size))
            board.marks.forEach { $0.draw() }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using:.png,properties:[:]) else { throw PadError("書き出しに失敗しました。") }
        return png
    }

    static func display(_ cg: CGImage) -> NSImage {
        NSImage(cgImage:cg,size:CGSize(width:cg.width,height:cg.height))
    }
}

struct Surface: NSViewRepresentable {
    @ObservedObject var pad: Pad
    func makeNSView(context: Context) -> DrawingView { DrawingView(pad) }
    func updateNSView(_ view: DrawingView, context: Context) {
        view.needsDisplay = true
        view.refreshPointer()
    }
}

final class DrawingView: NSView {
    let pad: Pad
    var preview: Mark?
    var anchor: CGPoint?
    var moving: Mark?
    var endpointIndex: Int?
    private var bending = false
    let hitCache = CanvasHitCache()
    var hoverTarget: CanvasTarget = .empty {
        didSet { if oldValue != hoverTarget { needsDisplay = true } }
    }
    var dragCursor: NSCursor?
    private var groupPreview: SelectionBox?
    private var boxHandle: BoxHandle?
    private var dragPosition: CGPoint?
    var boardID: UUID?
    var zoom: CGFloat = 1
    var pan: CGPoint = .zero
    var hand = false { didSet { refreshPointer() } }
    var panStart: CGPoint? { didSet { refreshPointer() } }
    private var marquee: CGRect?
    private var initialSelection = Set<UUID>()
    private var extendingSelection = false
    private var toggleOnClick: UUID?
    private var batch = [Mark]()
    private var batchPreview = [Mark]()
    private var duplicating = false
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    init(_ pad: Pad) {
        self.pad = pad
        super.init(frame:.zero)
        clipsToBounds = true
        trackPointer()
        pad.canvas = self
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        pan = limit(pan)
        pad.textField?.position(in:self)
        refreshPointer()
    }

    var fitScale: CGFloat {
        guard let size = pad.board?.size else { return 1 }
        let margins: CGFloat = pad.guidedSample ? 128 : 64
        return max(0.001,min((bounds.width-72)/size.width,(bounds.height-margins)/size.height))
    }
    var scale: CGFloat { fitScale * zoom }
    var paper: CGRect {
        let s = pad.board?.size ?? .zero
        let w = s.width*scale, h = s.height*scale
        return CGRect(x:(bounds.width-w)/2+pan.x,y:(bounds.height-h)/2+pan.y,width:w,height:h)
    }
    func selectionBox(_ mark: Mark, group: Bool = false) -> SelectionBox {
        let viewport = CGRect(x:-paper.minX/scale,y:-paper.minY/scale,
                              width:bounds.width/scale,height:bounds.height/scale)
        return SelectionBox(mark,scale:scale,viewport:viewport,isGroup:group)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let image = pad.image, let board = pad.board, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-3),blur:14,color:NSColor.black.withAlphaComponent(0.15).cgColor)
        NSColor.white.setFill()
        paper.fill()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.translateBy(x:paper.minX,y:paper.minY)
        ctx.scaleBy(x:scale,y:scale)
        var marks = board.marks
        if let field = pad.textField { marks.removeAll { $0.id == field.mark.id } }
        if !batchPreview.isEmpty && boardID == board.id {
            if duplicating { marks += batchPreview }
            else { marks = replacingBatch(in:marks) }
        }
        if let preview, boardID == board.id {
            if let index = marks.firstIndex(where: { $0.id == preview.id }) { marks[index] = preview }
            else { marks.append(preview) }
        }
        ctx.saveGState()
        Drawing.paint(image,marks:marks)
        ctx.restoreGState()
        if anchor == nil, case let .body(id) = hoverTarget, !pad.selectedIDs.contains(id),
           let item = marks.first(where:{ $0.id == id }) {
            drawHover(item)
        }
        if let marquee {
            NSColor.systemBlue.withAlphaComponent(0.09).setFill()
            marquee.fill()
            outline(marquee)
        }
        let hovered = anchor == nil ? hoverTarget.handle : nil
        if pad.selectedIDs.count > 1 {
            let selected = batchPreview.isEmpty ? pad.selectedMarks : batchPreview
            if marquee != nil {
                for item in selected { outline(item.imageBounds.insetBy(dx:-2/scale,dy:-2/scale)) }
            } else {
                let box = groupPreview ?? groupBox(selected)
                box?.draw(active:boxHandle,hover:hovered)
            }
        } else if let selected = batchPreview.first ?? marks.first(where: { $0.id == pad.selection }) {
            if selected.tool.isSegment {
                // Knobs are editor chrome, outside both the image clip and the PNG renderer.
                let length = selected.chordLength*scale
                func grip(_ point: CGPoint, hot: Bool, center: Bool = false) {
                    let r = min(hot ? 5.5 : 4.5, max(1.5,length/3)) / scale
                    let frame = CGRect(origin:point,size:.zero).insetBy(dx:-r,dy:-r)
                    let knob = NSBezierPath()
                    if center {
                        knob.move(to:CGPoint(x:frame.midX,y:frame.minY))
                        knob.line(to:CGPoint(x:frame.maxX,y:frame.midY))
                        knob.line(to:CGPoint(x:frame.midX,y:frame.maxY))
                        knob.line(to:CGPoint(x:frame.minX,y:frame.midY))
                        knob.close()
                        knob.lineJoinStyle = .round
                    } else { knob.appendOval(in:frame) }
                    (hot ? NSColor.systemBlue : .white).setFill()
                    knob.fill()
                    NSColor.white.setStroke()
                    knob.lineWidth = 4/scale
                    knob.stroke()
                    NSColor.systemBlue.setStroke()
                    knob.lineWidth = 1.5/scale
                    knob.stroke()
                }
                for (i,point) in selected.points.enumerated() {
                    grip(point,hot:endpointIndex == i || (anchor == nil && hoverTarget == .endpoint(i)))
                }
                if let point = selected.bendHandle(scale:scale) {
                    grip(point,hot:bending || (anchor == nil && hoverTarget == .bend),center:true)
                }
            } else {
                selectionBox(selected).draw(active:boxHandle,hover:hovered)
            }
        }
        ctx.restoreGState()
        for mark in sampleGuides { mark.draw() }
    }

    private func outline(_ rect: CGRect) {
        let path = NSBezierPath(rect:rect)
        NSColor.white.withAlphaComponent(0.8).setStroke()
        path.lineWidth = 3/scale
        path.stroke()
        NSColor.systemBlue.setStroke()
        path.lineWidth = 1.2/scale
        path.stroke()
    }

    private func replacingBatch(in marks: [Mark]) -> [Mark] {
        let changed = Dictionary(uniqueKeysWithValues:batchPreview.map { ($0.id,$0) })
        return marks.map { changed[$0.id] ?? $0 }
    }

    func location(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow,from:nil)
        return CGPoint(x:(p.x-paper.minX)/scale,y:(p.y-paper.minY)/scale)
    }

    override func mouseDown(with event: NSEvent) {
        if let field = pad.textField {
            field.finish()
            if pad.tool == .text { return }
        }
        window?.makeFirstResponder(self)
        if hand {
            panStart = convert(event.locationInWindow,from:nil)
            return
        }
        beginDrag(at:location(event),clickCount:event.clickCount,
                  extending:event.modifierFlags.contains(.shift),duplicate:event.modifierFlags.contains(.option))
    }

    func beginDrag(at p: CGPoint, clickCount: Int = 1, extending: Bool = false, duplicate: Bool = false) {
        resetDrag()
        guard let board = pad.board else { return }
        boardID = board.id
        if pad.tool == .select {
            let target = target(at:p)
            var hit: Mark?
            switch target {
            case let .body(id):
                hit = board.marks.first { $0.id == id }
            case let .box(handle):
                boxHandle = handle
                hit = pad.selectedMark
            case let .endpoint(index):
                endpointIndex = index
                hit = pad.selectedSegment
            case .bend:
                if clickCount > 1 { pad.straightenArrow(); return }
                bending = true
                hit = pad.selectedSegment
            case .group:
                break
            case .empty:
                startMarquee(p,extending:extending)
                return
            }

            // A Shift-click toggles membership. Waiting for mouse-up when a
            // member is already selected lets the same press constrain a drag.
            if extending, let hit {
                if pad.selectedIDs.contains(hit.id) { toggleOnClick = hit.id }
                else { pad.selectedIDs.insert(hit.id); return }
            } else if extending, target == .group {
                startMarquee(p,extending:true)
                return
            }
            if clickCount > 1, let hit, hit.tool == .text, boxHandle == nil || boxHandle == .move {
                editText(hit)
                return
            }
            let body = !bending && endpointIndex == nil && (boxHandle == nil || boxHandle == .move)
            let copying = duplicate && body
            if let hit, !pad.selectedIDs.contains(hit.id) { pad.selection = hit.id }
            if copying || pad.selectedIDs.count > 1 {
                batch = pad.selectedMarks
                duplicating = copying
            } else {
                guard let hit else { return }
                moving = hit
            }
            dragCursor = cursor(for:target,duplicate:copying)
            hoverTarget = .empty
        } else if pad.tool == .text, let mark = board.marks.last(where:{ $0.hit(p,tolerance:3/scale) }),
                  mark.tool == .text {
            editText(mark)
            return
        } else {
            guard CGRect(origin:.zero,size:board.size).contains(p) else { pad.selection = nil; return }
            let width = (pad.tool == .text ? pad.textSize/5.5 : pad.weight)/fitScale
            let mark = Mark(tool:pad.tool,color:pad.ink,width:width,points:[p])
            if pad.tool == .text { editText(mark); return }
            preview = mark
        }
        anchor = p
        needsDisplay = true
    }

    private func startMarquee(_ p: CGPoint, extending: Bool) {
        anchor = p
        hoverTarget = .empty
        dragCursor = .arrow
        initialSelection = pad.selectedIDs
        if !extending { pad.selectedIDs.removeAll() }
        marquee = CGRect(origin:p,size:.zero)
        extendingSelection = extending
    }

    func editText(_ mark: Mark) {
        guard let id = pad.board?.id else { return }
        pad.textField?.finish()
        pad.selection = nil
        AnnotationField(mark:mark,boardID:id).begin(in:self)
    }

    override func mouseDragged(with event: NSEvent) {
        if let last = panStart {
            let point = convert(event.locationInWindow,from:nil)
            panBy(point.x-last.x,point.y-last.y)
            panStart = point
            return
        }
        dragCursor?.set()
        drag(to:location(event),snap:event.modifierFlags.contains(.shift),centered:event.modifierFlags.contains(.option))
    }

    override func flagsChanged(with event: NSEvent) {
        if let dragPosition, moving != nil || !batch.isEmpty || preview?.tool.isSegment == true {
            drag(to:dragPosition,snap:event.modifierFlags.contains(.shift),centered:event.modifierFlags.contains(.option))
        } else {
            refreshPointer()
            super.flagsChanged(with:event)
        }
    }

    func drag(to raw: CGPoint, snap: Bool, centered: Bool = false) {
        guard let anchor, let board = pad.board, board.id == boardID else { return }
        let delta = CGPoint(x:raw.x-anchor.x,y:raw.y-anchor.y)
        if dragPosition == nil, moving != nil || !batch.isEmpty || marquee != nil,
           hypot(delta.x,delta.y)*scale < 2 { return }
        dragPosition = raw
        let p = raw.clamped(to:board.size)
        if marquee != nil {
            let rect = CGRect(x:min(anchor.x,raw.x),y:min(anchor.y,raw.y),
                              width:abs(anchor.x-raw.x),height:abs(anchor.y-raw.y))
            marquee = rect
            var ids = extendingSelection ? initialSelection : []
            let ranges = hitCache.bounds(for:board.marks)
            let query = rect.insetBy(dx:-1/scale,dy:-1/scale)
            for i in board.marks.indices where ranges[i].intersects(query) {
                let mark = board.marks[i]
                if mark.intersectsMarquee(rect,tolerance:1/scale) { ids.insert(mark.id) }
            }
            if ids != pad.selectedIDs { pad.selectedIDs = ids }
        } else if !batch.isEmpty {
            if let handle = boxHandle, handle != .move, let group = hitCache.frame(in:self), group.isGroup {
                let proxy = group.dragging(handle,from:anchor,to:raw,snap:snap,centered:centered,in:board.size)
                batchPreview = group.transform(batch,to:proxy)
                groupPreview = selectionBox(proxy,group:true)
            } else {
                let d = delta.constrainedAxis(snap)
                batchPreview = batch.shifted(dx:d.x,dy:d.y,in:board.size)
            }
        } else if var item = moving, bending {
            item.adjustBend(by:delta,scale:scale,in:board.size)
            preview = item
        } else if var item = moving, let index = endpointIndex {
            let old = item.points[index]
            let target = CGPoint(x:old.x + (raw.x-anchor.x),y:old.y + (raw.y-anchor.y))
            item.points[index] = target.endpoint(from:item.points[1-index],in:board.size,snap:snap)
            item.constrainBend(in:board.size)
            preview = item
        } else if let item = moving, let handle = boxHandle {
            preview = selectionBox(item).dragging(handle,from:anchor,to:raw,snap:snap,centered:centered,in:board.size)
        } else if let item = moving {
            let d = delta.constrainedAxis(snap)
            preview = item.translated(dx:d.x,dy:d.y,in:board.size)
        } else if preview?.tool.isSegment == true {
            preview?.points = [anchor,raw.endpoint(from:anchor,in:board.size,snap:snap)]
        } else if preview?.tool == .pen {
            preview?.points.append(p)
        } else {
            preview?.points = [anchor,p]
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if panStart != nil { panStart = nil; return }
        if preview?.tool.isSegment == true || (dragPosition != nil && (moving != nil || !batch.isEmpty)) {
            drag(to:location(event),snap:event.modifierFlags.contains(.shift),centered:event.modifierFlags.contains(.option))
        }
        finishDrag()
        if bounds.contains(convert(event.locationInWindow,from:nil)) { refreshPointer() }
        else { NSCursor.arrow.set() }
    }

    func finishDrag() {
        defer { resetDrag() }
        if let toggleOnClick, dragPosition == nil, boardID == pad.board?.id {
            pad.selectedIDs.remove(toggleOnClick)
            return
        }
        if !batchPreview.isEmpty, boardID == pad.board?.id, batch == pad.selectedMarks, batchPreview != batch {
            if duplicating { pad.insertCopies(batchPreview,offset:false) }
            else if let board = pad.board { pad.apply(replacingBatch(in:board.marks)) }
            return
        }
        guard let mark = preview, boardID == pad.board?.id else { return }
        if let moving, pad.selectedMark != moving { return }
        if mark.tool.isSegment {
            // An existing short line should still move after the window is resized.
            if (moving != nil && endpointIndex == nil) || mark.chordLength*scale >= 3 { pad.commit(mark) }
        } else if moving != nil || mark.tool == .pen || mark.tool == .text || max(mark.bounds.width,mark.bounds.height)*scale >= 3 {
            pad.commit(mark)
        }
    }

    private func resetDrag() {
        dragCursor = nil
        groupPreview = nil
        preview = nil; anchor = nil; moving = nil; endpointIndex = nil; boardID = nil; dragPosition = nil
        boxHandle = nil; bending = false
        marquee = nil; initialSelection = []; batch = []; batchPreview = []; duplicating = false; toggleOnClick = nil
        needsDisplay = true
    }

    override func cancelOperation(_ sender: Any?) {
        // The main window can remain key while a SwiftUI popover is open.
        if pad.annotationPicker != nil { pad.annotationPicker = nil; return }
        if marquee != nil { pad.selectedIDs = initialSelection }
        else if anchor == nil { pad.selection = nil }
        resetDrag()
        refreshPointer()
    }
    override func keyDown(with event: NSEvent) {
        if [51,117].contains(event.keyCode) { pad.deleteSelected() }
        else if event.keyCode == 53 { cancelOperation(nil) }
        else if let tool = Tool.allCases.first(where: { $0.key == event.charactersIgnoringModifiers }) {
            pad.tool = tool
        } else { super.keyDown(with:event) }
    }
}
