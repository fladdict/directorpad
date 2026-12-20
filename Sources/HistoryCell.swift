import AppKit

final class HistoryCell: NSTableCellView {
    static let reuseID = NSUserInterfaceItemIdentifier("historyCell")
    private static let horizontalInset: CGFloat = 17
    private static let verticalInset: CGFloat = 10

    // Size rows from the board, before the thumbnail arrives. Very tall
    // screenshots should still leave room for neighbors and drag targets.
    static func rowHeight(for size: CGSize) -> CGFloat {
        let width = HistorySidebar.width - 2*horizontalInset
        let height = (width * size.height / max(1,size.width)).rounded()
        return min(144,max(56,height)) + 2*verticalInset
    }

    var thumbnailFrame: CGRect {
        let box = bounds.insetBy(dx:Self.horizontalInset,dy:Self.verticalInset)
        guard let size = item?.size, box.width > 0, box.height > 0 else { return .zero }
        let scale = min(box.width/size.width,box.height/size.height)
        let w = max(1,size.width*scale), h = max(1,size.height*scale)
        return CGRect(x:bounds.midX-w/2,y:bounds.midY-h/2,width:w,height:h)
    }

    // Leave space for the menu, selection check and reply badge even on
    // unusually narrow strips. The selection outline follows the image itself.
    private var controlFrame: CGRect {
        thumbnailFrame.union(CGRect(x:bounds.midX-32,y:bounds.midY-28,width:64,height:56))
    }
    private weak var table: HistoryTable?
    private var item: Board?
    private(set) var thumbnail: NSImage?
    private var pixels: CGImage?
    private var loading: Task<Void,Never>?
    private var failed = false
    private var selected = false
    private var current = false
    private var checked = false
    private var tracking: NSTrackingArea?
    private var hovering = false { didSet { updateButton() } }
    private var showingMenu = false { didSet { updateButton() } }
    let more = NSButton()
    override var isFlipped: Bool { true }

    init() {
        super.init(frame:.zero)
        identifier = Self.reuseID
        more.isBordered = false
        more.title = ""
        more.image = NSImage(systemSymbolName:"ellipsis",accessibilityDescription:nil)?
            .withSymbolConfiguration(.init(pointSize:13,weight:.semibold))
        more.imagePosition = .imageOnly
        more.contentTintColor = NSColor(hex:"242427")
        more.setAccessibilityLabel("画像の操作")
        more.wantsLayer = true
        more.layer?.cornerRadius = 13
        more.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
        more.layer?.borderColor = NSColor.black.withAlphaComponent(0.09).cgColor
        more.layer?.borderWidth = 0.75
        more.target = self
        more.action = #selector(openMenu)
        more.isHidden = true
        addSubview(more)
        setAccessibilityCustomActions([NSAccessibilityCustomAction(name:"画像の操作を表示") { [weak self] in
            self?.accessibilityPerformShowMenu() ?? false
        }])
    }

    required init?(coder: NSCoder) { fatalError() }
    deinit { loading?.cancel() }

    func update(_ board: Board, table: HistoryTable, selected: Bool, current: Bool) {
        self.table = table
        let checked = selected && table.numberOfSelectedRows > 1
        if selected != self.selected || current != self.current || checked != self.checked {
            self.selected = selected
            self.current = current
            self.checked = checked
            needsDisplay = true
        }
        guard item?.id != board.id || item?.revision != board.revision else { return }
        let newAsset = item?.placement.asset != board.placement.asset
        item = board
        needsLayout = true
        let source = board.sourceRequest == nil ? "画像" : "AIの返答"
        setAccessibilityLabel("\(source)、\(board.width) × \(board.height)、注釈 \(board.marks.count)件")
        if newAsset {
            loading?.cancel()
            pixels = nil
            failed = false
            let url = table.pad.store.asset(board.placement.asset)
            loading = Task { [weak self] in
                let result = await HistoryThumbnails.shared.load(url)
                guard !Task.isCancelled, let self else { return }
                pixels = result
                failed = result == nil
                renderThumbnail()
            }
        }
        renderThumbnail()
    }

    private func renderThumbnail() {
        thumbnail = item.flatMap { board in pixels.map { Drawing.thumbnail($0,board:board) } }
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let box = controlFrame
        more.frame = CGRect(x:(box.maxX-30).rounded(),y:(box.minY+4).rounded(),width:26,height:26)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],
                                  owner:self,userInfo:nil)
        addTrackingArea(area)
        tracking = area
        refreshHover()
    }

    private func refreshHover() {
        guard let window, window.isKeyWindow else { hovering = false; return }
        hovering = visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream,from:nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    private func updateButton() {
        more.isHidden = !hovering && !showingMenu
        needsDisplay = true
    }

    @objc func openMenu() {
        guard let item, let menu = table?.actions(for:item.id) else { return }
        showingMenu = true
        menu.popUp(positioning:nil,at:CGPoint(x:more.frame.minX,y:more.frame.maxY+3),in:self)
        showingMenu = false
        refreshHover()
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let id = item?.id else { return false }
        DispatchQueue.main.async { [weak self] in
            guard let self, item?.id == id, window != nil else { return }
            openMenu()
        }
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = thumbnailFrame
        guard rect.width > 0, rect.height > 0 else { return }
        let radius = min(4,rect.width/2,rect.height/2)
        let mask = NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius)
        let blue = NSColor(hex:"1463D6")
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.12)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = CGSize(width:0,height:-1)
        shadow.set()
        NSColor.white.setFill()
        mask.fill()
        NSGraphicsContext.restoreGraphicsState()
        if let thumbnail {
            NSGraphicsContext.saveGraphicsState()
            mask.addClip()
            thumbnail.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            NSGraphicsContext.restoreGraphicsState()
        } else if failed {
            drawBadge("exclamationmark.triangle",at:rect.center)
        }
        NSColor.black.withAlphaComponent(hovering || showingMenu ? 0.22 : 0.08).setStroke()
        mask.lineWidth = 1
        mask.stroke()
        if selected {
            let ring = NSBezierPath(roundedRect:rect.insetBy(dx:-3,dy:-3),xRadius:radius+3,yRadius:radius+3)
            blue.setStroke()
            ring.lineWidth = current ? 2 : 1.25
            ring.stroke()
        }
        let box = controlFrame
        if checked {
            drawBadge("checkmark",at:CGPoint(x:box.minX+14,y:box.minY+14),fill:blue)
        }
        if item?.sourceRequest != nil {
            drawBadge("arrow.turn.down.right",at:CGPoint(x:box.maxX-14,y:box.maxY-14))
        }
    }

    private func drawBadge(_ symbol: String, at center: CGPoint, fill: NSColor = .white) {
        let rect = CGRect(x:center.x-10,y:center.y-10,width:20,height:20)
        fill.setFill()
        NSBezierPath(ovalIn:rect).fill()
        let style = NSImage.SymbolConfiguration(pointSize:10,weight:.semibold)
            .applying(.init(paletteColors:[fill == .white ? .darkGray : .white]))
        let icon = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)?.withSymbolConfiguration(style)
        icon?.draw(in:rect.insetBy(dx:4,dy:4),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
}
