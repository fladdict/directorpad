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
    let peer = Peer(id:UUID(),pid:100,name:"Example",supportsSwitch:true,application:.chatGPT,supportsAccess:true)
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

    let unknown = Peer(id:UUID(),pid:101,name:"ChatGPT",supportsSwitch:true,supportsAccess:true)
    precondition(peer.label == "ChatGPT" && unknown.label == "未確認のアプリ")
    for call in [AccessCall(peer:peer,action:.image), AccessCall(peer:peer,action:.list),
                 AccessCall(peer:peer,action:.image,original:true), AccessCall(peer:unknown,action:.image),
                 AccessCall(peer:unknown,action:.list)] {
        var item = initial
        item.note = String(repeating:"指示文が長い場合", count:40)
        let prompt = AccessPrompt(call:call,target:item,authorizedScope:.ask)
        let view = NSHostingView(rootView:AccessDialog(prompt:prompt,preview:pad.image,count:1000) { _,_ in
            preconditionFailure("Merely opening the prompt cannot approve a request")
        })
        window.contentView = view
        window.setContentSize(view.fittingSize)
        RunLoop.current.run(until:Date().addingTimeInterval(0.05))
        let size = view.fittingSize
        precondition(abs(size.width-490) < 1 && size.height >= 200 && size.height <= 560)
    }
    precondition(pad.requests.isEmpty && pad.accessRules == AccessRules())
    print("PASS  image, list, original and unverified access prompts fit with long notes and do not grant access")
}
