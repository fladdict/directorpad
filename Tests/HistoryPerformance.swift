import AppKit

// Optional local comparison of storage and connection lookup costs, independent of GUI rendering.
func measureHistory() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.child("HistoryMeasure-" + UUID().uuidString)
    let store = try Store(root:root)
    defer { try? fm.removeItem(at:root) }
    let ctx = CGContext(data:nil,width:200,height:120,bitsPerComponent:8,bytesPerRow:800,
                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let png = try Raster.png(ctx.makeImage()!)
    let peer = Peer(id:UUID(),pid:getpid(),name:"Synthetic",supportsSwitch:true,serverVersion:MCP.version)
    try store.setMCPEnabled(true)
    try store.peers.child(peer.id.uuidString).save(peer)
    let trace = Mark(tool:.pen,color:"FF0000",width:2,points:(0..<100).map{ CGPoint(x:$0,y:$0) })
    let asset = UUID()
    try png.write(to:store.asset(asset))
    func mean(_ action: () throws -> Void) rethrows -> Double {
        let start = DispatchTime.now()
        for _ in 0..<10 { try action() }
        return Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds)/1e7
    }
    var boards = [Board]()
    for n in 1...500 {
        let board = Board(asset:asset,width:200,height:120,marks:[trace])
        boards.append(board)
        let request = Request(peer:peer,boardID:board.id,revision:board.revision,original:false)
        try fm.createDirectory(at:store.folder(request.id),withIntermediateDirectories:false)
        try store.folder(request.id).child("request.json").save(request)
        if [10,100,500].contains(n) {
            try store.history.save(boards)
            store.signalRequestChange()
            let pad = Pad(store)
            let write = mean { pad.save(pad.recent[0]) }
            precondition(pad.saveProblem == nil && pad.board?.revision == 10)
            let token = store.requestToken
            let idle = try mean { _ = try ConnectionState(store,lastToken:token,force:false) }
            let full = try mean { _ = try ConnectionState(store) }
            print(String(format:"%d boards: edit %.2f ms, idle check %.2f ms, full scan %.2f ms",n,write,idle,full))
            try pad.prepareToQuit()
        }
    }
}
