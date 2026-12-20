import AppKit

// The gesture only rearranges this list. No item or image goes on a pasteboard.
final class WorkDrag: NSView {
    let move: WorkMove
    private let image: NSImage?
    private var location = NSPoint.zero
    private var timer: Timer?
    private var lineY: CGFloat = 0
    private var pointer = NSPoint.zero

    init(move: WorkMove, image: NSImage?) {
        self.move = move
        self.image = image
        super.init(frame:.zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func track(_ location: NSPoint) {
        self.location = location
        update(scroll:false)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        removeFromSuperview()
    }

    // Continue scrolling even when the pointer rests at the viewport edge.
    private func update(scroll: Bool) {
        guard let table = superview as? HistoryTable, let clip = table.enclosingScrollView?.contentView else {
            stop()
            return
        }
        let point = table.convert(location,from:nil)
        let visible = table.visibleRect
        isHidden = !visible.contains(point)
        let edge = min(32,visible.height/4)
        let step = isHidden ? 0 : max(0,point.y-visible.maxY+edge) - max(0,visible.minY+edge-point.y)
        let target = max(0,min(table.bounds.height-visible.height,visible.minY+step/3))
        if abs(target-visible.minY) >= 0.5 {
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval:1/60,repeats:true) { [weak self] _ in
                    self?.update(scroll:true)
                }
            }
            if scroll {
                clip.scroll(to:NSPoint(x:visible.minX,y:target))
                table.enclosingScrollView?.reflectScrolledClipView(clip)
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
        guard !isHidden else { return }
        frame = table.visibleRect
        let gap = table.insertionGap(at:table.convert(location,from:nil))
        let y = gap == table.numberOfRows ? table.rect(ofRow:gap-1).maxY : table.rect(ofRow:gap).minY
        lineY = max(3,min((y-frame.minY).rounded(),bounds.height-3))
        pointer = convert(location,from:nil)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let blue = NSColor(hex:"1463D6")
        let x = min(pointer.x+8,bounds.maxX-82)
        let y = lineY < bounds.midY ? max(pointer.y+9,lineY+9) : min(pointer.y-55,lineY-55)
        let card = NSRect(x:x.rounded(),y:y.rounded(),width:72,height:46)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 6
        shadow.shadowOffset = NSSize(width:0,height:-1)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect:card,xRadius:6,yRadius:6).fill()
        NSGraphicsContext.restoreGraphicsState()
        if let image {
            let scale = min((card.width-6)/image.size.width,(card.height-6)/image.size.height)
            let w = image.size.width*scale, h = image.size.height*scale
            image.draw(in:CGRect(x:card.midX-w/2,y:card.midY-h/2,width:w,height:h),
                       from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        blue.setFill()
        if move.moving.count > 1 {
            let text = NSAttributedString(string:String(move.moving.count),attributes:[
                .font:NSFont.systemFont(ofSize:11,weight:.semibold),.foregroundColor:NSColor.white
            ])
            let size = text.size()
            let width = max(18,size.width+10)
            let badge = NSRect(x:card.maxX-width+5,y:card.minY-6,width:width,height:18)
            NSBezierPath(roundedRect:badge,xRadius:9,yRadius:9).fill()
            text.draw(at:NSPoint(x:badge.midX-size.width/2,y:badge.midY-size.height/2))
        }
        blue.setFill()
        NSBezierPath(rect:NSRect(x:11,y:lineY-1,width:bounds.width-22,height:2)).fill()
        for x in [CGFloat(8),bounds.width-14] {
            NSBezierPath(ovalIn:NSRect(x:x,y:lineY-3,width:6,height:6)).fill()
        }
    }
}
