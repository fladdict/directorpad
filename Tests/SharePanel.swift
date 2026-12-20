import SwiftUI

// Render the actual sheets in an offscreen window. The fake peer is in the
// disposable model only. No copy, connection, or publish action is invoked.
func testSharePanels(_ png: Data) throws {
    let root = FileManager.default.temporaryDirectory.child("SharePanel-" + UUID().uuidString)
    let pad = Pad(try Store(root:root))
    let oldGuide = UserDefaults.standard.object(forKey:AIClient.guideKey)
    defer {
        UserDefaults.standard.set(oldGuide,forKey:AIClient.guideKey)
        try? FileManager.default.removeItem(at:root)
    }
    try pad.open(png)
    let window = NSWindow(contentRect:CGRect(x:0,y:0,width:590,height:500),
                          styleMask:.borderless,backing:.buffered,defer:false)
    pad.window = window
    let available = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? 810
    let maximum = max(254,available-108)
    func settle<Content: View>(_ view: NSHostingView<Content>) -> CGFloat {
        for _ in 0..<3 {
            RunLoop.current.run(until:Date().addingTimeInterval(0.08))
            window.setContentSize(view.fittingSize)
            view.layoutSubtreeIfNeeded()
        }
        let frame = view.bounds
        precondition(abs(frame.width-590) < 1 && frame.height >= 125 && frame.height <= maximum+1)
        return frame.height
    }

    pad.panel = .share
    let initial = pad.board!
    let share = NSHostingView(rootView:ShareView(pad:pad))
    window.contentView = share
    let off = settle(share)
    precondition(!pad.mcpEnabled && pad.requests.isEmpty && pad.panel == .share)
    try pad.setMCPEnabled(true)
    let waiting = settle(share)
    precondition(pad.mcpEnabled && pad.peers.isEmpty && waiting >= off-1)
    let peer = Peer(id:UUID(),pid:100,name:"Example",supportsSwitch:true)
    pad.peers = [peer]
    let connected = settle(share)
    precondition(connected > waiting || waiting >= maximum-1)
    precondition(pad.requests.isEmpty && pad.board == initial)
    pad.peers = []
    let disconnected = settle(share)
    precondition(abs(disconnected-waiting) < 1 && pad.requests.isEmpty)
    let stored = try pad.store.requests()
    precondition(stored.isEmpty && pad.board == initial)
    print("PASS  share methods, off, waiting, connected, disconnected, no automatic publishing")
    func check(_ sheet: some View) {
        let view = NSHostingView(rootView:sheet)
        window.contentView = view
        _ = settle(view)
    }
    pad.panel = .connection
    for client in AIClient.allCases {
        UserDefaults.standard.set(client.rawValue,forKey:AIClient.guideKey)
        check(ConnectView(pad:pad,back:{}))
    }
    pad.panel = .storage
    check(StorageView(pad:pad))
    pad.panel = .inbox
    check(Inbox(pad:pad))
    precondition(pad.board == initial && pad.requests.isEmpty && pad.mcpEnabled)
    print("PASS  bounded sheet layout for four client guides, storage and shared history")
}
