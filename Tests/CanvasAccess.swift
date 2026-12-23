import AppKit

private func waitForCall(_ pad: Pad) throws {
    let until = Date().addingTimeInterval(4)
    while Date() < until {
        let state = try ConnectionState(pad.store,poll:true)
        if !state.pending.isEmpty {
            pad.applyConnections(state)
            return
        }
        RunLoop.current.run(until:Date().addingTimeInterval(0.02))
    }
    throw PadError("Access test did not receive the request")
}

private func response(_ client: Client, denied: Bool = false) throws -> [JSON] {
    let result = try client.readResponse()
    let content = result["content"] as! [JSON]
    precondition((result["isError"] as? Bool ?? false) == denied, "\(content.first?["text"] ?? "empty")")
    return content
}

private func listing(_ client: Client) throws -> CanvasList {
    let content = try response(client)
    return try JSONDecoder().decode(CanvasList.self,from:Data((content[0]["text"] as! String).utf8))
}

private func readSnapshot(_ client: Client) throws -> JSON {
    let content = try response(client)
    precondition(content.count == 2 && content[1]["mimeType"] as? String == "image/png")
    return try JSONSerialization.jsonObject(with:Data((content[0]["text"] as! String).utf8)) as! JSON
}

// Real stdio children, isolated library. A test binary is not a trusted AI app.
func testCanvasAccess(_ png: Data) throws {
    let root = FileManager.default.temporaryDirectory.child("CanvasAccess-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let store = try Store(root:root)
    let pad = Pad(store)
    let first = try Client(root)
    let second = try Client(root)
    defer { first.stop(); second.stop() }
    try first.call("get_canvas",denied:true)
    try pad.setMCPEnabled(true)
    try first.call("get_canvas",denied:true) // no editor lease
    let lease = try EditorLease(store)!
    defer { withExtendedLifetime(lease) {} }
    precondition(pad.peers.count == 2 && pad.peers.allSatisfy { $0.application == nil })
    try first.call("get_canvas",["canvasId":"not-an-id"],denied:true)
    try first.call("get_canvas",["image":"unrecognized"],denied:true)
    try first.call("list_canvases",["includeAll":"true"],denied:true)
    let current: JSON = ["name":"get_canvas","arguments":JSON()]
    let list: JSON = ["name":"list_canvases","arguments":JSON()]
    func select(_ handle: UUID) -> JSON {
        ["name":"get_canvas","arguments":["canvasId":handle.uuidString]]
    }
    try first.start("tools/call",current)
    try waitForCall(pad)
    _ = try response(first,denied:true)
    precondition(pad.accessPrompt == nil && pad.requests.isEmpty)
    try pad.open(png)
    pad.commit(Mark(tool:.text,color:"F43F38",width:2,points:[CGPoint(x:15,y:20)],text:"first"))
    let older = pad.board!
    try pad.open(png)
    let active = pad.board!
    try first.start("tools/call",current)
    try waitForCall(pad)
    guard let prompt = pad.accessPrompt else { preconditionFailure("No permission prompt") }
    precondition(prompt.target == active && pad.requests.isEmpty)
    pad.decideAccess(prompt,.always,scope:.all)
    _ = try response(first,denied:true)
    precondition(pad.accessRules == AccessRules())

    try first.start("tools/call",current)
    try waitForCall(pad)
    let stale = pad.accessPrompt!
    try pad.show(older)
    pad.decideAccess(stale,.once,scope:.current)
    _ = try response(first,denied:true)
    precondition(pad.requests.isEmpty)
    try first.start("tools/call",current)
    try waitForCall(pad)
    let cancelled = pad.accessPrompt!
    try first.cancel()
    _ = try first.send("ping")
    pad.applyConnections(try ConnectionState(store,poll:true))
    precondition(pad.accessPrompt == nil)
    pad.decideAccess(cancelled,.once,scope:.current)
    precondition(pad.requests.isEmpty)
    print("PASS  MCP off, editor absent, invalid arguments, untrusted launcher, missing or changed canvas, client cancellation")

    try first.start("tools/call",current)
    let end = Date().addingTimeInterval(4)
    while pad.accessPrompt == nil && Date() < end {
        pad.pollConnections()
        RunLoop.current.run(until:Date().addingTimeInterval(0.025))
    }
    guard let once = pad.accessPrompt else { preconditionFailure("Monitor missed the request") }
    pad.decideAccess(once,.once,scope:.current)
    let image = try readSnapshot(first)
    let id = image["requestId"] as! String
    precondition(((image["marks"] as? [JSON])?.first?["text"] as? String) == "first")
    precondition(image["originalAllowed"] as? Bool == false)
    let saved = try store.requests()
    precondition(saved.count == 1 && saved[0].fetched && saved[0].boardID == older.id)
    let manual = try first.call("list_shared_requests")
    precondition(manual[0]["text"] as? String == "[]")
    try first.call("get_request",["requestId":id],denied:true)
    try first.call("get_request",["requestId":id,"image":"original"],denied:true)
    try second.call("get_request",["requestId":id],denied:true)
    let reply: JSON = ["requestId":id,"resultId":"return","pngBase64":png.base64EncodedString()]
    try second.call("add_result",reply,denied:true)
    try pad.show(active)
    try first.call("add_result",reply)
    try first.call("add_result",reply)
    pad.applyConnections(try ConnectionState(store,poll:true))
    precondition(pad.board == active && pad.unseen == 1 && pad.requests.first?.resultID == "return")
    precondition(pad.message?.contains("画像を取得") == true)
    precondition(pad.recent.count == 2)
    print("PASS  one-time current read via stdio, no replay or cross-session reads, separate idempotent reply")

    try first.start("tools/call",list)
    try waitForCall(pad)
    precondition(pad.accessPrompt?.call.action == .list)
    pad.decideAccess(pad.accessPrompt!,.once,scope:.current)
    let limited = try listing(first)
    precondition(limited.scope == .current && limited.singleUse && limited.items.count == 1)
    precondition(limited.items.first!.isCurrent)
    try pad.show(older)
    try first.start("tools/call",select(limited.items[0].canvasId))
    try waitForCall(pad)
    _ = try response(first,denied:true)
    try pad.show(active)
    try first.start("tools/call",list)
    try waitForCall(pad)
    pad.decideAccess(pad.accessPrompt!,.once,scope:.all)
    let all = try listing(first)
    precondition(all.scope == .all && all.items.count == 2 && all.singleUse)
    let past = all.items.first { !$0.isCurrent }!
    precondition(past.annotationCount == 1 && past.createdAt != nil && past.canvasId != older.id)
    try second.start("tools/call",select(past.canvasId))
    try waitForCall(pad)
    _ = try response(second,denied:true)
    try first.start("tools/call",select(past.canvasId))
    try waitForCall(pad)
    precondition(pad.accessPrompt == nil)
    let pastImage = try readSnapshot(first)
    precondition(((pastImage["marks"] as? [JSON])?.first?["text"] as? String) == "first")
    precondition(pad.board == active)
    try first.start("tools/call",select(all.items.first!.canvasId))
    try waitForCall(pad)
    _ = try response(first,denied:true)
    try first.start("tools/call",current)
    try waitForCall(pad)
    pad.decideAccess(pad.accessPrompt!,.deny,scope:.current)
    _ = try response(first,denied:true)
    print("PASS  scoped history listing, one selection, expiring opaque handles, isolated peers, no editor navigation")

    try first.start("tools/call",["name":"get_canvas","arguments":["image":"original"]])
    try waitForCall(pad)
    precondition(pad.accessPrompt?.call.original == true)
    pad.decideAccess(pad.accessPrompt!,.once,scope:.current)
    let original = try readSnapshot(first)
    precondition(original["originalAllowed"] as? Bool == true)
    try first.start("tools/call",current)
    try waitForCall(pad)
    try pad.setMCPEnabled(false)
    _ = try response(first,denied:true)
    precondition(pad.accessPrompt == nil && pad.accessSelections.isEmpty)
    precondition(pad.requests.allSatisfy(\.revoked))
    print("PASS  explicit original access, MCP disable during approval, outstanding reply revocation")
}

// Model a verified installation independently from the unsigned command-line
// test runner. The stdio test above exercises the real unverified path.
func testAccessSettings(_ png: Data) throws {
    let root = FileManager.default.temporaryDirectory.child("AccessSettings-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let store = try Store(root:root)
    let lease = try EditorLease(store)!
    defer { withExtendedLifetime(lease) {} }
    let pad = Pad(store)
    try pad.open(png)
    let first = pad.board!
    try pad.open(png)
    let second = pad.board!
    func fake(_ app:AgentApp) throws -> Peer {
        let peer = Peer(id:UUID(),pid:getpid(),name:"identical-name",supportsSwitch:true,serverVersion:MCP.version,
                        application:app,supportsAccess:true)
        try store.peers.child(peer.id.uuidString).save(peer)
        return peer
    }
    let chatA = try fake(.chatGPT), chatB = try fake(.chatGPT), claude = try fake(.claude)
    try pad.setMCPEnabled(true)
    func start(_ peer:Peer, _ action:AccessCall.Action = .image, handle: UUID? = nil, original: Bool = false) throws -> AccessCall {
        let job = AccessCall(peer:peer,action:action,canvasID:handle,original:original)
        try store.submitAccess(job)
        try waitForCall(pad)
        return job
    }
    func denied(_ call: AccessCall) throws {
        guard case .failure = try store.waitForAccess(call) else { preconditionFailure("unexpected access") }
    }
    func opened(_ call:AccessCall) throws -> Request {
        guard case .image(let id) = try store.waitForAccess(call) else { preconditionFailure("missing image") }
        return try store.folder(id).child("request.json").load(Request.self)
    }
    func list(_ call:AccessCall) throws -> CanvasList {
        guard case .list(let rows) = try store.waitForAccess(call) else { preconditionFailure("missing list") }
        return rows
    }
    pad.verifyLauncher = { _,_ in false }
    try denied(start(chatA))
    precondition(pad.accessPrompt == nil)
    pad.verifyLauncher = { _,_ in true }
    let initial = try start(chatA)
    precondition(pad.accessPrompt?.target == second)
    pad.decideAccess(pad.accessPrompt!,.always,scope:.current)
    let image = try opened(initial)
    precondition(image.boardID == second.id && image.peer == chatA)
    let persisted = try store.accessRules()
    precondition(persisted[.chatGPT] == .current && persisted[.claude] == .ask)
    try pad.show(first)
    let sameApp = try opened(start(chatB))
    precondition(sameApp.boardID == first.id && sameApp.peer == chatB && pad.accessPrompt == nil)
    let limited = try list(start(chatA,.list))
    precondition(limited.items.count == 1 && !limited.singleUse && limited.items[0].isCurrent)
    try denied(start(chatA,handle:second.id))
    let original = try start(chatA,original:true)
    precondition(pad.accessPrompt?.call.original == true)
    pad.decideAccess(pad.accessPrompt!,.deny,scope:.current)
    try denied(original)
    precondition(pad.accessRules[.chatGPT] == .current)
    let alternate = try start(claude)
    pad.decideAccess(pad.accessPrompt!,.deny,scope:.current)
    try denied(alternate)
    try denied(start(claude))
    precondition(pad.accessPrompt == nil && pad.accessRules[.claude] == .denied)
    print("PASS  verified app grouping, persisted grants, app isolation, raw ID rejection, original always asks, remembered denial")

    try pad.setAccess(.chatGPT,to:.all)
    let all = try list(start(chatB,.list))
    precondition(all.items.count == 2 && !all.singleUse)
    let handle = all.items.first { !$0.isCurrent }!.canvasId
    let old = try opened(start(chatB,handle:handle))
    precondition(old.boardID == second.id && pad.board == first)
    let more = try opened(start(chatB,handle:all.items.first { $0.isCurrent }!.canvasId))
    precondition(more.boardID == first.id)
    try pad.setAccess(.chatGPT,to:.current)
    try denied(start(chatB,handle:handle))
    precondition(pad.requests.allSatisfy(\.revoked))
    try pad.setAccess(.chatGPT,to:.ask)
    let again = try start(chatB)
    pad.decideAccess(pad.accessPrompt!,.always,scope:.all)
    _ = try opened(again)
    let restored = Pad(store)
    precondition(restored.accessRules[.chatGPT] == .all && restored.accessRules[.claude] == .denied)
    try pad.setMCPEnabled(false)
    try pad.setMCPEnabled(true)
    precondition(pad.accessRules[.chatGPT] == .ask && pad.accessRules[.claude] == .denied)
    print("PASS  all images, multiple selections, scope downgrade, reset, relaunch, disabling clears grants")

    let expired = AccessCall(peer:chatA,action:.image,timeout:0.35)
    try store.submitAccess(expired)
    try waitForCall(pad)
    let late = pad.accessPrompt!
    RunLoop.current.run(until:expired.expires.addingTimeInterval(0.01))
    pad.decideAccess(late,.always,scope:.all)
    precondition(!store.isPending(expired) && pad.accessRules[.chatGPT] == .ask)
    let changed = try start(chatA)
    pad.verifyLauncher = { _,_ in false }
    pad.decideAccess(pad.accessPrompt!,.always,scope:.all)
    try denied(changed)
    precondition(pad.accessRules[.chatGPT] == .ask)
    pad.verifyLauncher = { _,_ in true }
    let cancelled = try start(chatA)
    let oldPrompt = pad.accessPrompt!
    pad.decideAccess(oldPrompt,.cancel,scope:.all)
    try denied(cancelled)
    let fresh = try start(chatB)
    pad.decideAccess(oldPrompt,.always,scope:.all)
    precondition(pad.accessPrompt?.id == fresh.id && pad.accessRules[.chatGPT] == .ask)
    pad.decideAccess(pad.accessPrompt!,.once,scope:.all)
    let once = try opened(fresh)
    precondition(once.boardID == first.id && pad.accessRules[.chatGPT] == .ask)
    print("PASS  timeout, launcher changed, Escape, stale button ignored, one-time approval never persists")

    let request = try start(chatA,.list)
    pad.decideAccess(pad.accessPrompt!,.once,scope:.all)
    let onceList = try list(request)
    let previous = onceList.items.first(where:\.isCurrent)!.canvasId
    pad.commit(Mark(tool:.text,color:"F43F38",width:3,points:[CGPoint(x:10,y:20)],text:"private addition"))
    try denied(start(chatA,handle:previous))
    let olderList = try start(chatB,.list)
    pad.decideAccess(pad.accessPrompt!,.once,scope:.all)
    let previousList = try list(olderList)
    let valid = previousList.items.first { !$0.isCurrent }!.canvasId
    let newerList = try start(chatB,.list)
    pad.decideAccess(pad.accessPrompt!,.once,scope:.current)
    _ = try list(newerList)
    try denied(start(chatB,handle:valid))
    print("PASS  edited revision and replaced one-time list cannot be read with stale handles")
}
