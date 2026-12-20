import SwiftUI

// Exercise the real grouped toolbar at the minimum supported width, without
// opening the user's camera, changing their clipboard, or showing a window.
func testToolbar(_ png: Data) throws {
    _ = NSApplication.shared
    let root = FileManager.default.temporaryDirectory.child("PadToolbar-" + UUID().uuidString)
    let pad = Pad(try Store(root:root))
    defer { try? FileManager.default.removeItem(at:root) }
    let toolbar = WorkspaceToolbar(pad)
    let size = CGSize(width:835,height:498)
    let window = NSWindow(contentRect:CGRect(origin:.zero,size:size),
                          styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    toolbar.install(on:window)
    let host = NSHostingView(rootView:Workspace(pad:pad).overlay { ToolbarHintOverlay(hints:toolbar.hints) })
    window.contentView = host
    window.setContentSize(size)
    pad.window = window
    func settle(_ seconds: Double = 0.15) {
        RunLoop.current.run(until:Date().addingTimeInterval(seconds))
        host.layoutSubtreeIfNeeded()
    }
    func anchors(in view: NSView) -> [ToolbarHintAnchor] {
        if let anchor = view as? ToolbarHintAnchor { return [anchor] }
        return view.subviews.flatMap(anchors)
    }
    func buttons() -> [ToolbarHintAnchor] {
        window.toolbar!.items.compactMap(\.view).flatMap(anchors)
    }
    func checkHover(_ button: ToolbarHintAnchor, enabled: Bool = true, checkTimeout: Bool = false) {
        let rect = button.convert(button.bounds,to:nil)
        let point = CGPoint(x:rect.midX,y:rect.midY)
        let event = NSEvent.mouseEvent(with:.mouseMoved,location:point,modifierFlags:[],timestamp:0,
                                       windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:0,pressure:0)!
        precondition(button.hitTest(point) == nil && !button.trackingAreas.isEmpty)
        precondition(button.enabled == enabled)
        button.mouseEntered(with:event)
        settle(0.35)
        precondition(toolbar.hints.current == nil)
        button.mouseExited(with:event)
        settle(0.28)
        precondition(toolbar.hints.current == nil)
        button.mouseEntered(with:event)
        settle(0.65)
        if !enabled {
            precondition(toolbar.hints.current == nil)
            button.mouseExited(with:event)
            return
        }
        let tip = toolbar.hints.current
        precondition(tip?.title == button.title && tip?.shortcut == button.shortcut && tip?.center == rect.midX)
        if checkTimeout {
            settle(2.08)
            precondition(toolbar.hints.current == nil)
        }
        button.mouseExited(with:event)
        precondition(toolbar.hints.current == nil)
    }
    settle()
    let start = buttons()
    precondition(start.count == 3 && start.contains { $0.title == "設定" })
    checkHover(start.first { $0.shortcut == "⌃⌘S" }!,enabled:false)
    let capture = start.first { $0.shortcut == "⇧⌘2" }!
    precondition(capture.bounds.width >= 32 && capture.bounds.height >= 32 && capture.title.contains("撮影"))
    checkHover(capture,checkTimeout:true)
    try pad.open(png)
    settle()
    let editing = buttons()
    precondition(editing.count == 9 && editing.allSatisfy { !$0.title.isEmpty && $0.title.count <= 8 })
    precondition(Set(editing.map(\.shortcut)) == ["⇧⌘2","⌃⌘S","⌘Z","⇧⌘Z","⌘C","","⌘−","⌘0","⌘＋"])
    let fit = editing.first { $0.shortcut == "⌘0" }!
    let zoomIn = editing.first { $0.shortcut == "⌘＋" }!
    let zoomOut = editing.first { $0.shortcut == "⌘−" }!
    let center = fit.convert(fit.bounds,to:nil).midX
    precondition(abs(center-size.width/2) <= 1)
    checkHover(fit)
    checkHover(editing.first { $0.shortcut == "⇧⌘Z" }!,enabled:false)
    checkHover(editing.first { $0.title == "設定" }!)
    let copy = editing.first { $0.shortcut == "⌘C" }!
    let mark = Mark(tool:.pen,color:"F43F38",width:2,points:[.zero])
    pad.commit(mark)
    pad.selection = mark.id
    settle()
    precondition(buttons().first { $0.title == copy.title }?.shortcut == "")
    precondition(buttons().first { $0.shortcut == "⌘Z" }?.enabled == true)
    precondition(editing.allSatisfy { $0.bounds.width >= 32 && $0.bounds.height >= 32 })
    precondition(!pad.hasShareHistory && pad.unseen == 0)
    let actions = window.toolbar!.items.last!.view!
    let width = actions.bounds.width
    let request = Request(peer:Peer(id:UUID(),pid:1,name:"Test"),boardID:pad.board!.id,
                          revision:1,original:false,resultID:"1")
    pad.requests = [request]
    settle()
    precondition(pad.hasShareHistory && pad.unseen == 1 && actions.bounds.width > width)
    let right = actions.convert(actions.bounds,to:nil)
    let left = capture.convert(capture.bounds,to:nil)
    precondition(right.maxX <= size.width && right.minX > zoomIn.convert(zoomIn.bounds,to:nil).maxX)
    precondition(left.maxX < zoomOut.convert(zoomOut.bounds,to:nil).minX)
    precondition(abs(fit.convert(fit.bounds,to:nil).midX-center) <= 1)
    pad.requests[0].opened = true
    settle()
    precondition(pad.hasShareHistory && pad.unseen == 0 && actions.bounds.width == width)
    pad.requests = []
    settle()
    precondition(!pad.hasShareHistory)
    print("PASS  compact toolbar, enabled icons only, hover delay, timeout, dismissal and selection shortcuts")
    print("PASS  unread-only toolbar action, fit at minimum width, shared history available after opening")

    // Check the final layout after a toggle and a quick reversal, without
    // depending on the machine's refresh rate or Reduce Motion preference.
    let original = UserDefaults.standard.object(forKey:"historyVisible")
    defer { UserDefaults.standard.set(original,forKey:"historyVisible") }
    let canvas = pad.canvas!
    let board = pad.board!
    precondition(pad.zoomStatus.label == "全体")
    pad.zoomIn()
    precondition(pad.zoomStatus.label == "125%")
    pad.zoomOut()
    precondition(pad.zoomStatus.label == "全体")
    canvas.panBy(10,12)
    precondition(pad.zoomStatus.label == "100%")
    pad.fitCanvas()
    precondition(pad.zoomStatus.percent == nil && canvas.pan == .zero)
    canvas.zoomBy(20,around:.zero)
    settle()
    precondition(canvas.zoom == 16 && pad.zoomStatus.label == "1600%" && !zoomIn.enabled && zoomOut.enabled)
    canvas.zoomBy(0.001)
    settle()
    precondition(canvas.zoom == 0.1 && pad.zoomStatus.label == "10%" && zoomIn.enabled && !zoomOut.enabled)
    canvas.zoomBy(1.01)
    precondition(pad.zoomStatus.label == "10%" && pad.zoomStatus.canReduce)
    pad.fitCanvas()
    pad.zoomIn()
    canvas.panBy(10,12)
    print("PASS  centered zoom controls, fit, pan, shared magnification and limits")
    let initialPan = canvas.pan
    func checkHistory(_ visible: Bool) {
        settle(0.55)
        let frame = canvas.convert(canvas.bounds,to:host)
        let inset: CGFloat = visible ? HistorySidebar.width : 0
        precondition(abs(frame.minX-inset) < 1 && abs(frame.maxX-host.bounds.maxX) < 1)
        precondition(pad.canvas === canvas && pad.board == board && pad.selection == mark.id)
        precondition(canvas.zoom == 1.25 && canvas.pan == initialPan)
        precondition(buttons().contains { $0.shortcut == "⌃⌘S" && $0.title == (visible ? "作業一覧を隠す" : "作業一覧を表示") })
    }
    pad.historyVisible = true
    checkHistory(true)
    pad.historyVisible = false
    settle(0.075)
    pad.historyVisible = true
    checkHistory(true)
    pad.historyVisible = false
    checkHistory(false)
    pad.historyVisible = true
    checkHistory(true)
    try pad.open(png)
    settle()
    precondition(pad.zoomStatus.label == "全体" && canvas.zoom == 1 && canvas.pan == .zero)
    print("PASS  sidebar open, interrupted close, full-width canvas, reopen, zoom, pan, selection and hints")
}
