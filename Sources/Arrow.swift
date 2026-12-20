import AppKit

extension Mark {
    var chordLength: CGFloat {
        guard points.count == 2 else { return 0 }
        return hypot(points[1].x-points[0].x, points[1].y-points[0].y)
    }

    // Keep the endpoints in points[0...1]. A signed offset perpendicular to
    // the chord survives copies, translations, group rotations and scaling.
    private func midpoint(offset: CGFloat) -> CGPoint {
        let a = points[0], b = points[1]
        return CGPoint(x:(a.x+b.x)/2 - (b.y-a.y)*offset,
                       y:(a.y+b.y)/2 + (b.x-a.x)*offset)
    }

    // A quadratic passes halfway between the chord midpoint and the control
    // point at t = 1/2, so the draggable grip lies on the rendered stroke.
    var arrowControl: CGPoint? {
        guard tool == .arrow, points.count == 2, let bend else { return nil }
        return midpoint(offset:2*bend)
    }

    func bendHandle(scale: CGFloat) -> CGPoint? {
        guard tool == .arrow, points.count == 2 else { return nil }
        let p = midpoint(offset:bend ?? 0)
        // Leave room for the endpoint grips and for moving a short arrow.
        guard hypot(p.x-points[0].x,p.y-points[0].y)*scale >= 21 else { return nil }
        return p
    }

    mutating func adjustBend(by delta: CGPoint, scale: CGFloat, in size: CGSize) {
        guard tool == .arrow, points.count == 2 else { return }
        let dx = points[1].x-points[0].x, dy = points[1].y-points[0].y
        let length = chordLength
        guard length > 0 else { return }
        let distance = (bend ?? 0)*length + (dx*delta.y - dy*delta.x)/length
        bend = abs(distance)*scale <= 3 ? nil : distance/length
        constrainBend(in:size)
    }

    mutating func constrainBend(in size: CGSize) {
        guard let bend, points.count == 2 else { return }
        let a = points[0], b = points[1]
        // For a quadratic inside an edge, a control point can extend past
        // that edge by at most the geometric mean of the endpoint distances.
        func limit(_ start: CGFloat, _ end: CGFloat, _ direction: CGFloat, _ edge: CGFloat) -> CGFloat {
            guard direction != 0 else { return 1 }
            let x = max(0,direction > 0 ? edge-start : start)
            let y = max(0,direction > 0 ? edge-end : end)
            return (x+y+2*sqrt(x*y))/(4*abs(direction))
        }
        let sign: CGFloat = bend < 0 ? -1 : 1
        let amount = min(abs(bend),1,
                         limit(a.x,b.x,(a.y-b.y)*sign,size.width),
                         limit(a.y,b.y,(b.x-a.x)*sign,size.height))
        self.bend = amount == 0 ? nil : amount*sign
    }

    var arrowWings: [CGPoint] {
        guard tool == .arrow, points.count == 2 else { return [] }
        let start = points[0], end = points[1]
        let tangent = arrowControl ?? start
        let angle = atan2(end.y-tangent.y,end.x-tangent.x)
        let length = min(chordLength*0.48,width*4.6)
        return [angle-0.54,angle+0.54].map {
            CGPoint(x:end.x-length*cos($0),y:end.y-length*sin($0))
        }
    }

    // One path for the canvas, pointer feedback, hit testing and export.
    var segmentPath: CGPath {
        let path = CGMutablePath()
        guard points.count == 2 else { return path }
        let end = points[1]
        path.move(to:points[0])
        if let control = arrowControl { path.addQuadCurve(to:end,control:control) }
        else { path.addLine(to:end) }
        for wing in arrowWings {
            path.move(to:end)
            path.addLine(to:wing)
        }
        return path
    }

    func strokedSegment(radius: CGFloat) -> CGPath {
        segmentPath.copy(strokingWithWidth:2*radius,lineCap:.round,lineJoin:.round,miterLimit:1)
    }
}
