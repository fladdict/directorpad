import AppKit

extension CGRect {
    var center: CGPoint { CGPoint(x:midX,y:midY) }
    var corners: [CGPoint] {
        [CGPoint(x:minX,y:minY), CGPoint(x:maxX,y:minY),
         CGPoint(x:maxX,y:maxY), CGPoint(x:minX,y:maxY)]
    }
}

extension CGPoint {
    func constrainedAxis(_ enabled: Bool) -> CGPoint {
        guard enabled else { return self }
        return abs(x) >= abs(y) ? CGPoint(x:x,y:0) : CGPoint(x:0,y:y)
    }

    func rotated(_ angle: CGFloat, around origin: CGPoint = .zero) -> CGPoint {
        guard angle != 0 else { return self }
        let dx = x-origin.x, dy = y-origin.y
        return CGPoint(x:origin.x + dx*cos(angle) - dy*sin(angle),
                       y:origin.y + dx*sin(angle) + dy*cos(angle))
    }
}

extension Mark {
    var angle: CGFloat { (rotationDegrees ?? 0) * .pi / 180 }

    // The original path and font stay editable; only the on-canvas dimensions change.
    var bounds: CGRect {
        let original = baseBounds
        guard let stretch else { return original }
        return CGRect(origin:original.origin,size:CGSize(width:original.width*stretch.width,
                                                        height:original.height*stretch.height))
    }

    var imageTransform: CGAffineTransform {
        guard angle != 0 || stretch != nil else { return .identity }
        let box = bounds
        var t = CGAffineTransform(translationX:box.midX,y:box.midY)
            .rotated(by:angle).translatedBy(x:-box.midX,y:-box.midY)
        if let stretch {
            t = t.translatedBy(x:box.minX,y:box.minY)
                .scaledBy(x:stretch.width,y:stretch.height)
                .translatedBy(x:-box.minX,y:-box.minY)
        }
        return t
    }

    var imageCorners: [CGPoint] {
        let box = bounds
        return box.corners.map { $0.rotated(angle,around:box.center) }
    }

    var imageBounds: CGRect {
        guard angle != 0 else { return bounds }
        return imageCorners.reduce(CGRect.null) { $0.union(CGRect(origin:$1,size:.zero)) }
    }

    func translated(dx: CGFloat, dy: CGFloat, in size: CGSize) -> Mark {
        let rect = imageBounds
        func offset(_ delta: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            // If rotation causes overflow, allow movement back without a jump.
            min(max(delta,min(low,0)),max(high,0))
        }
        let x = offset(dx,-rect.minX,size.width-rect.maxX)
        let y = offset(dy,-rect.minY,size.height-rect.maxY)
        var result = self
        result.points = points.map { CGPoint(x:$0.x+x,y:$0.y+y) }
        return result
    }

    func resized(to box: CGRect) -> Mark {
        var result = self
        if tool == .rectangle {
            result.points = [box.origin,CGPoint(x:box.maxX,y:box.maxY)]
        } else {
            let original = baseBounds
            let dx = box.minX-original.minX, dy = box.minY-original.minY
            result.points = points.map { CGPoint(x:$0.x+dx,y:$0.y+dy) }
            result.stretch = CGSize(width:box.width/max(original.width,0.001),
                                    height:box.height/max(original.height,0.001))
        }
        return result
    }
}

enum BoxHandle: Equatable {
    // Signs identify each handle in the unrotated local axes.
    case resize(Int,Int)
    case move
    case rotate

    static let all: [BoxHandle] = [
        .resize(-1,-1), .resize(0,-1), .resize(1,-1),
        .resize(-1,0), .move, .resize(1,0),
        .resize(-1,1), .resize(0,1), .resize(1,1), .rotate
    ]

    static let group: [BoxHandle] = [
        .resize(-1,-1), .resize(1,-1), .resize(-1,1), .resize(1,1), .move, .rotate
    ]
}

struct SelectionBox {
    let mark: Mark
    let scale: CGFloat
    let frame: CGRect
    let angle: CGFloat
    let rotationBase: CGPoint
    let rotationGrip: CGPoint
    let isGroup: Bool
    var handles: [BoxHandle] { isGroup ? BoxHandle.group : BoxHandle.all }

    init(_ mark: Mark, scale: CGFloat, viewport: CGRect, isGroup: Bool = false) {
        self.isGroup = isGroup
        self.mark = mark
        self.scale = scale
        let box = mark.bounds
        // Enlarge only the UI for tiny marks. Drag deltas still use the true geometry.
        let border = 3/scale + (mark.tool == .rectangle ? mark.width/2 : 0)
        frame = box.insetBy(dx:-max(border,16/scale-box.width/2),
                            dy:-max(border,16/scale-box.height/2))
        angle = mark.angle
        // Avoid collapsing the rotation grip into the top resize handle.
        // On a screen edge, prefer another free side over covering a knob.
        let safe = viewport.insetBy(dx:11/scale,dy:11/scale)
        let directions = [CGPoint(x:0,y:-1),CGPoint(x:0,y:1),CGPoint(x:1,y:0),CGPoint(x:-1,y:0)]
        let area = frame
        let radians = angle
        func grip(_ axis: CGPoint, _ distance: CGFloat) -> (CGPoint,CGPoint) {
            let start = CGPoint(x:area.midX+axis.x*area.width/2,y:area.midY+axis.y*area.height/2)
            let end = CGPoint(x:start.x+axis.x*distance/scale,y:start.y+axis.y*distance/scale)
            return (start.rotated(radians,around:area.center),end.rotated(radians,around:area.center))
        }
        var placement = grip(directions[0],24)
        search: for distance: CGFloat in [24,21,-22] {
            for axis in directions {
                let reach = axis.x == 0 ? area.height : area.width
                if distance < 0 && reach*scale < 84 { continue }
                let proposal = grip(axis,distance)
                if safe.contains(proposal.1) { placement = proposal; break search }
            }
        }
        rotationBase = placement.0
        rotationGrip = placement.1
    }

    func position(_ handle: BoxHandle) -> CGPoint {
        let point: CGPoint
        switch handle {
        case .move: return frame.center
        case .rotate: return rotationGrip
        case let .resize(x,y):
            point = CGPoint(x:frame.midX+CGFloat(x)*frame.width/2,
                            y:frame.midY+CGFloat(y)*frame.height/2)
        }
        return point.rotated(angle,around:frame.center)
    }

    func contains(_ point: CGPoint) -> Bool {
        frame.insetBy(dx:-2/scale,dy:-2/scale).contains(point.rotated(-angle,around:frame.center))
    }

    // Drawn size, target size and rotation band are all in screen points.
    // Overlapping targets on small marks go to the nearest grip.
    func handle(at point: CGPoint) -> BoxHandle? {
        let local = point.rotated(-angle,around:frame.center)
        let dx = abs(local.x-frame.midX) - frame.width/2
        let dy = abs(local.y-frame.midY) - frame.height/2
        guard max(dx,dy)*scale <= 40 else { return nil }
        var nearest: BoxHandle?
        var distance = CGFloat.infinity
        for handle in handles {
            let p = position(handle)
            let d = hypot(point.x-p.x,point.y-p.y)*scale
            let radius: CGFloat = handle == .rotate ? 11 : handle == .move ? 7 : 9
            if d <= radius && d < distance { nearest = handle; distance = d }
        }
        if let nearest { return nearest }
        // The corner itself always resizes. Only its outside arc rotates.
        if max(dx,dy)*scale >= 4 && min(dx,dy)*scale >= -5 && hypot(dx,dy)*scale <= 21 {
            return .rotate
        }
        return nil
    }

    // Recompute every preview from the mouse-down geometry to avoid drift.
    func dragging(_ handle: BoxHandle, from start: CGPoint, to end: CGPoint,
                  snap: Bool, centered: Bool = false, in size: CGSize) -> Mark {
        let delta = CGPoint(x:end.x-start.x,y:end.y-start.y)
        guard delta != .zero else { return mark }
        switch handle {
        case .move:
            let offset = delta.constrainedAxis(snap)
            return mark.translated(dx:offset.x,dy:offset.y,in:size)
        case .rotate:
            let center = frame.center
            guard hypot(end.x-center.x,end.y-center.y)*scale > 1 else { return mark }
            let initial = atan2(start.y-center.y,start.x-center.x)
            let current = atan2(end.y-center.y,end.x-center.x)
            var degrees = (angle + current-initial)*180 / .pi
            if snap { degrees = (degrees/15).rounded()*15 }
            var result = mark
            result.rotationDegrees = degrees.remainder(dividingBy:360)
            return result
        case let .resize(x,y):
            let d = delta.rotated(-angle)
            let multiple: CGFloat = centered ? 2 : 1
            let sx = CGFloat(x), sy = CGFloat(y)
            let box = mark.bounds
            let w = box.width, h = box.height, minimum = 2/scale
            var dw = x == 0 ? 0 : max(min(w,minimum)-w, multiple*sx*d.x)
            var dh = y == 0 ? 0 : max(min(h,minimum)-h, multiple*sy*d.y)
            if (snap || isGroup) && x != 0 && y != 0 && w > 0 && h > 0 {
                let ratio = max(multiple*(sx*d.x*w+sy*d.y*h)/(w*w+h*h), min(1,minimum/min(w,h))-1)
                dw = w*ratio
                dh = h*ratio
            }
            // Each corner travels in a straight line. Limit all deltas together at the
            // first image edge so the opposite handle stays fixed, even after rotation.
            var fraction: CGFloat = 1
            for (i,original) in mark.imageCorners.enumerated() {
                let left = i == 0 || i == 3
                let top = i < 2
                let xFactor: CGFloat = centered ? (left ? -0.5 : 0.5) : (left ? min(sx,0) : max(sx,0))
                let yFactor: CGFloat = centered ? (top ? -0.5 : 0.5) : (top ? min(sy,0) : max(sy,0))
                let shift = CGPoint(x:xFactor*dw,y:yFactor*dh).rotated(angle)
                // Ignore round-off in the stationary axis of a 90° rotation.
                if shift.x > 1e-8 { fraction = min(fraction,(size.width-original.x)/shift.x) }
                if shift.x < -1e-8 { fraction = min(fraction,-original.x/shift.x) }
                if shift.y > 1e-8 { fraction = min(fraction,(size.height-original.y)/shift.y) }
                if shift.y < -1e-8 { fraction = min(fraction,-original.y/shift.y) }
            }
            guard fraction > 0 else { return mark }
            dw *= fraction
            dh *= fraction
            let offset = centered ? .zero : CGPoint(x:sx*dw/2,y:sy*dh/2).rotated(angle)
            return mark.resized(to:CGRect(x:box.minX+offset.x-dw/2,y:box.minY+offset.y-dh/2,
                                          width:w+dw,height:h+dh))
        }
    }
}

extension SelectionBox {
    func draw(active: BoxHandle?, hover: BoxHandle? = nil) {
        let blue = NSColor.systemBlue
        let outline = NSBezierPath()
        outline.move(to:position(.resize(-1,-1)))
        outline.line(to:position(.resize(1,-1)))
        outline.line(to:position(.resize(1,1)))
        outline.line(to:position(.resize(-1,1)))
        outline.close()
        outline.move(to:rotationBase)
        outline.line(to:position(.rotate))
        NSColor.white.withAlphaComponent(0.9).setStroke()
        outline.lineWidth = 2.5/scale
        outline.stroke()
        blue.setStroke()
        outline.lineWidth = 1/scale
        outline.stroke()

        for handle in handles {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let p = position(handle)
            let transform = NSAffineTransform()
            transform.translateX(by:p.x,yBy:p.y)
            transform.scale(by:1/scale)
            if case .resize = handle { transform.rotate(byRadians:angle) }
            transform.concat()

            let hot = handle == (active ?? hover)
            let path: NSBezierPath
            let r: CGFloat = hot ? 4.5 : 3.5
            switch handle {
            case .resize:
                path = NSBezierPath(roundedRect:CGRect(x:-r,y:-r,width:2*r,height:2*r),xRadius:1.3,yRadius:1.3)
            case .move:
                path = NSBezierPath(ovalIn:CGRect(x:-r,y:-r,width:2*r,height:2*r))
            case .rotate:
                let radius: CGFloat = hot ? 9 : 8
                path = NSBezierPath(ovalIn:CGRect(x:-radius,y:-radius,width:radius*2,height:radius*2))
            }
            NSColor.white.setStroke()
            path.lineWidth = 3
            path.stroke()
            (hot ? blue : .white).setFill()
            path.fill()
            blue.setStroke()
            path.lineWidth = 1.35
            path.stroke()
            if handle == .move {
                (hot ? NSColor.white : blue).setFill()
                NSBezierPath(ovalIn:CGRect(x:-1.5,y:-1.5,width:3,height:3)).fill()
            } else if handle == .rotate {
                let arrow = NSBezierPath()
                arrow.appendArc(withCenter:.zero,radius:4,startAngle:-10,endAngle:285)
                let tip = arrow.currentPoint
                arrow.move(to:CGPoint(x:tip.x-1.5,y:tip.y-2.5))
                arrow.line(to:tip)
                arrow.line(to:CGPoint(x:tip.x-2.5,y:tip.y+1.5))
                arrow.lineWidth = 1.5
                arrow.lineCapStyle = .round
                arrow.lineJoinStyle = .round
                (hot ? NSColor.white : blue).setStroke()
                arrow.stroke()
            }
        }
    }
}
