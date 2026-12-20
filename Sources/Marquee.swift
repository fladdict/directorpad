import AppKit

extension Mark {
    // Do not select a diagonal line or a rotated label just because the
    // marquee clips a blank corner of its axis-aligned bounding rectangle.
    func intersectsMarquee(_ marquee: CGRect, tolerance: CGFloat) -> Bool {
        let stroke: CGFloat = tool == .text ? 0 : width/2
        let sx = stretch?.width ?? 1, sy = stretch?.height ?? 1
        let c = cos(angle), s = sin(angle)
        let rect = marquee.insetBy(dx:-tolerance-stroke*hypot(sx*c,sy*s),
                                    dy:-tolerance-stroke*hypot(sx*s,sy*c))
        if tool.isSegment {
            if arrowControl != nil {
                return strokedSegment(radius:stroke+tolerance).intersects(CGPath(rect:marquee,transform:nil))
            }
            let end = points[1]
            return rect.crosses(points[0],end) || arrowWings.contains { rect.crosses(end,$0) }
        }
        if tool == .pen {
            let transform = imageTransform
            var last = points[0].applying(transform)
            if rect.contains(last) { return true }
            for point in points.dropFirst() {
                let next = point.applying(transform)
                if rect.crosses(last,next) { return true }
                last = next
            }
            return false
        }
        let box = bounds
        if box.contains(rect.center.rotated(-angle,around:box.center)) { return true }
        let corners = imageCorners
        return corners.indices.contains { rect.crosses(corners[$0],corners[($0+1)%4]) }
    }
}

private extension CGRect {
    // Clip a finite segment on both axes. Parallel and point-sized segments
    // have no division by zero and touching the marquee counts as a hit.
    func crosses(_ a: CGPoint, _ b: CGPoint) -> Bool {
        var start: CGFloat = 0, end: CGFloat = 1
        func clip(_ p: CGFloat,_ q: CGFloat,_ low: CGFloat,_ high: CGFloat) -> Bool {
            if p == q { return p >= low && p <= high }
            let t0 = (low-p)/(q-p), t1 = (high-p)/(q-p)
            start = max(start,min(t0,t1))
            end = min(end,max(t0,t1))
            return start <= end
        }
        return clip(a.x,b.x,minX,maxX) && clip(a.y,b.y,minY,maxY)
    }
}
