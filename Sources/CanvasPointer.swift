import AppKit

// Pointer feedback and mouse-down share the same hit test, including the
// transparent margin around a grip. All tolerances are in display points.
enum CanvasTarget: Equatable {
    case empty
    case body(UUID)
    case group
    case endpoint(Int)
    case bend
    case box(BoxHandle)

    var handle: BoxHandle? {
        if case let .box(handle) = self { return handle }
        return nil
    }
}

// This cache belongs to one DrawingView. A board write drops every range,
// while selection changes or navigation only affect the interactive frame.
final class CanvasHitCache {
    private var ranges: [CGRect]?
    private var selected: (paper: CGRect, viewport: CGSize, box: SelectionBox)?

    func reset() {
        ranges = nil
        selected = nil
    }

    func resetSelection() { selected = nil }

    func frame(in view: DrawingView) -> SelectionBox? {
        guard !view.pad.selectedIDs.isEmpty else { return nil }
        let paper = view.paper
        let size = view.bounds.size
        if let selected, selected.paper == paper, selected.viewport == size { return selected.box }
        let box: SelectionBox
        if let mark = view.pad.selectedMark {
            guard !mark.tool.isSegment else { return nil }
            box = view.selectionBox(mark)
        } else {
            guard let group = view.groupBox(view.pad.selectedMarks) else { return nil }
            box = group
        }
        selected = (paper,size,box)
        return box
    }

    func bounds(for marks: [Mark]) -> [CGRect] {
        if let ranges, ranges.count == marks.count { return ranges }
        let rects = marks.map { mark in
            // Include wings, stroke width and the largest possible projection
            // of the local tolerance on a rotated annotation's horizontal axis.
            let box = mark.arrowWings.reduce(mark.imageBounds) { $0.union(CGRect(origin:$1,size:.zero)) }
            return box.insetBy(dx:-mark.width*1.42,dy:-mark.width*1.42)
        }
        ranges = rects
        return rects
    }
}

extension DrawingView {
    func target(at point: CGPoint) -> CanvasTarget {
        guard let board = pad.board else { return .empty }
        let tolerance = 5 / scale
        var interior: CanvasTarget = .empty
        if let selected = pad.selectedSegment {
            if let index = selected.handle(at:point,scale:scale) { return .endpoint(index) }
            if let p = selected.bendHandle(scale:scale),
               hypot(p.x-point.x,p.y-point.y)*scale <= 7 { return .bend }
            if selected.hit(point,tolerance:tolerance) { return .body(selected.id) }
        } else if let box = hitCache.frame(in:self) {
            if let handle = box.handle(at:point) { return .box(handle) }
            if box.contains(point) { interior = box.isGroup ? .group : .body(box.mark.id) }
        }
        let ranges = hitCache.bounds(for:board.marks)
        let reach = tolerance * 1.42
        for i in board.marks.indices.reversed() where ranges[i].insetBy(dx:-reach,dy:-reach).contains(point) {
            let mark = board.marks[i]
            if mark.hit(point,tolerance:tolerance) { return .body(mark.id) }
        }
        return interior
    }

    func cursor(for target: CanvasTarget, duplicate: Bool) -> NSCursor {
        if panStart != nil { return .closedHand }
        if hand { return .openHand }
        switch target {
        case .empty: return .arrow
        case .endpoint, .bend: return .crosshair
        case .body, .group, .box(.move): return duplicate ? .dragCopy : SelectionCursor.move
        case .box(.rotate): return SelectionCursor.rotate
        case let .box(.resize(x,y)):
            let angle = pad.selectedMark?.angle ?? 0
            return SelectionCursor.resize(x:x,y:y,angle:angle)
        }
    }

    func trackPointer() {
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.inVisibleRect,
            .mouseEnteredAndExited,.mouseMoved,.cursorUpdate],owner:self,userInfo:nil))
    }

    func refreshPointer() {
        guard let window, window.isKeyWindow, window.attachedSheet == nil, window.isVisible,
              let content = window.contentView else { return }
        let location = window.mouseLocationOutsideOfEventStream
        let position = convert(location,from:nil)
        guard bounds.contains(position), content.hitTest(content.superview?.convert(location,from:nil) ?? location) === self
        else {
            hoverTarget = .empty
            return
        }
        updatePointer(at:position,modifiers:NSEvent.modifierFlags)
    }

    private func updatePointer(at location: CGPoint, modifiers: NSEvent.ModifierFlags) {
        if let dragCursor, anchor != nil {
            dragCursor.set()
            return
        }
        let point = CGPoint(x:(location.x-paper.minX)/scale,y:(location.y-paper.minY)/scale)
        let onCanvas = paper.contains(location)
        let pointer: NSCursor
        if hand || panStart != nil {
            hoverTarget = .empty
            pointer = panStart == nil ? .openHand : .closedHand
        } else if pad.tool == .select {
            hoverTarget = target(at:point)
            pointer = cursor(for:hoverTarget,duplicate:modifiers.contains(.option))
        } else {
            hoverTarget = .empty
            pointer = !onCanvas ? .arrow : pad.tool == .text ? .iBeam : .crosshair
        }
        if NSCursor.current !== pointer { pointer.set() }
    }

    override func cursorUpdate(with event: NSEvent) { mouseMoved(with:event) }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with:event) }
    override func mouseExited(with event: NSEvent) {
        hoverTarget = .empty
        if anchor == nil && panStart == nil { NSCursor.arrow.set() }
    }
    override func mouseMoved(with event: NSEvent) {
        guard let window, window.attachedSheet == nil, pad.textField == nil else { return }
        updatePointer(at:convert(event.locationInWindow,from:nil),modifiers:event.modifierFlags)
    }

    // A slim preview distinguishes a target from its actual selection. This
    // never participates in PNG export, thumbnails or the MCP snapshot.
    func drawHover(_ mark: Mark) {
        let path = NSBezierPath()
        if mark.tool.isSegment {
            path.cgPath = mark.segmentPath
        } else if mark.tool == .pen {
            let transform = mark.imageTransform
            path.move(to:mark.points[0].applying(transform))
            for point in mark.points.dropFirst() { path.line(to:point.applying(transform)) }
        } else {
            let corners = mark.bounds.insetBy(dx:-2/scale,dy:-2/scale).corners
            let center = mark.bounds.center
            path.move(to:corners[0].rotated(mark.angle,around:center))
            for corner in corners.dropFirst() { path.line(to:corner.rotated(mark.angle,around:center)) }
            path.close()
        }
        path.lineWidth = 1/scale
        NSColor.systemBlue.withAlphaComponent(0.78).setStroke()
        path.stroke()
    }
}

enum SelectionCursor {
    // Four axes cover all screen-space rotations of corners and edge grips.
    static func axis(x: Int, y: Int, angle: CGFloat) -> Int {
        let radians = atan2(CGFloat(y),CGFloat(x)) + angle
        return Int((radians * 4 / .pi).rounded()) & 3
    }

    static func resize(x: Int, y: Int, angle: CGFloat) -> NSCursor {
        let direction = axis(x:x,y:y,angle:angle)
        if #available(macOS 15.0, *) {
            let positions: [NSCursor.FrameResizePosition] = [.right,.bottomRight,.bottom,.bottomLeft]
            return .frameResize(position:positions[direction],directions:.all)
        }
        switch direction {
        case 0: return .resizeLeftRight
        case 1: return falling
        case 2: return .resizeUpDown
        default: return rising
        }
    }

    private static func vector(_ build: @escaping (NSBezierPath) -> Void) -> NSCursor {
        let image = NSImage(size:CGSize(width:28,height:28),flipped:true) { _ in
            let path = NSBezierPath()
            build(path)
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            for (width,tone) in [(4.0,NSColor.white),(1.9,NSColor.black)] {
                tone.setStroke()
                path.lineWidth = width
                path.stroke()
            }
            return true
        }
        return NSCursor(image:image,hotSpot:CGPoint(x:14,y:14))
    }

    private static func arrows(_ angles: [CGFloat]) -> NSCursor {
        vector { path in
            let center = CGPoint(x:14,y:14)
            for angle in angles {
                let tip = CGPoint(x:24,y:14).rotated(angle,around:center)
                path.move(to:center)
                path.line(to:tip)
                path.line(to:CGPoint(x:20.5,y:10.5).rotated(angle,around:center))
                path.move(to:tip)
                path.line(to:CGPoint(x:20.5,y:17.5).rotated(angle,around:center))
            }
        }
    }

    static let move = arrows([0,.pi/2,.pi,3 * .pi/2])
    private static let falling = arrows([.pi/4,5 * .pi/4])
    private static let rising = arrows([3 * .pi/4,7 * .pi/4])
    static let rotate = vector { path in
        path.appendArc(withCenter:CGPoint(x:14,y:14),radius:8,startAngle:0,endAngle:270)
        path.move(to:CGPoint(x:10,y:2.5))
        path.line(to:CGPoint(x:14,y:6))
        path.line(to:CGPoint(x:10,y:9.5))
        path.move(to:CGPoint(x:18.5,y:18))
        path.line(to:CGPoint(x:22,y:14))
        path.line(to:CGPoint(x:25.5,y:18))
    }
}
