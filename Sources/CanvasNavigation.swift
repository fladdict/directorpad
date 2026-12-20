import AppKit
import Combine

// Report magnification relative to the fitted image. Only the toolbar observes
// these changes, so a pinch or pan never reloads the sidebar and inspector.
final class ZoomStatus: ObservableObject {
    static let range: ClosedRange<CGFloat> = 0.1...16
    @Published private(set) var percent: Int?
    var label: String { percent.map { "\($0)%" } ?? "全体" }
    @Published private(set) var canEnlarge = true
    @Published private(set) var canReduce = true

    func update(zoom: CGFloat, pan: CGPoint) {
        let fitted = abs(zoom-1) < 0.00001 && abs(pan.x) < 0.5 && abs(pan.y) < 0.5
        let next = fitted ? nil : Int((zoom*100).rounded())
        if next != percent { percent = next }
        // A pinch can round to a displayed limit before reaching it.
        if canEnlarge != (zoom < Self.range.upperBound) { canEnlarge = zoom < Self.range.upperBound }
        if canReduce != (zoom > Self.range.lowerBound) { canReduce = zoom > Self.range.lowerBound }
    }
}

extension Pad {
    func zoomIn() { canvas?.zoomBy(1.25) }
    func zoomOut() { canvas?.zoomBy(0.8) }
    func fitCanvas() { canvas?.resetViewport() }
}

extension DrawingView {
    func limit(_ offset: CGPoint) -> CGPoint {
        func clamp(_ proposed: CGFloat, _ viewport: CGFloat, _ content: CGFloat) -> CGFloat {
            let reach = max(0,(viewport+content)/2-min(64,content/2,viewport/2))
            return min(max(proposed,-reach),reach)
        }
        return CGPoint(x:clamp(offset.x,bounds.width,paper.width),
                       y:clamp(offset.y,bounds.height,paper.height))
    }

    func resetViewport() {
        pad.textField?.finish()
        if anchor != nil { cancelOperation(nil) }
        hand = false
        panStart = nil
        zoom = 1
        pan = .zero
        refreshViewport()
    }

    private func refreshViewport() {
        pad.zoomStatus.update(zoom:zoom,pan:pan)
        needsDisplay = true
        refreshPointer()
    }

    func zoomBy(_ factor: CGFloat, around focus: CGPoint? = nil) {
        guard anchor == nil, panStart == nil, factor.isFinite, factor > 0 else { return }
        pad.textField?.finish()
        let p = focus ?? bounds.center
        let before = paper.center
        let old = zoom
        let limits = ZoomStatus.range
        zoom = min(limits.upperBound,max(limits.lowerBound,zoom*factor))
        let ratio = zoom/old
        pan = limit(CGPoint(x:p.x+(before.x-p.x)*ratio-bounds.midX,
                            y:p.y+(before.y-p.y)*ratio-bounds.midY))
        refreshViewport()
    }

    func panBy(_ dx: CGFloat, _ dy: CGFloat) {
        guard anchor == nil else { return }
        pad.textField?.finish()
        pan = limit(CGPoint(x:pan.x+dx,y:pan.y+dy))
        refreshViewport()
    }

    override func magnify(with event: NSEvent) {
        zoomBy(1+event.magnification,around:convert(event.locationInWindow,from:nil))
    }

    override func scrollWheel(with event: NSEvent) {
        let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 14
        let dy = event.scrollingDeltaY*multiplier
        if event.modifierFlags.contains(.command) {
            zoomBy(exp(dy*0.01),around:convert(event.locationInWindow,from:nil))
        } else if dy != 0 || event.scrollingDeltaX != 0 {
            panBy(event.scrollingDeltaX*multiplier,dy)
        }
    }
}
