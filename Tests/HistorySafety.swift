import AppKit

private func expectError(_ body: () throws -> Void, line: UInt = #line) {
    do {
        try body()
        preconditionFailure("Expected an error",line:line)
    } catch {}
}

private func withStore(_ body: (Store) throws -> Void) throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.child("HistorySafety-" + UUID().uuidString)
    defer { try? fm.removeItem(at:root) }
    try body(Store(root:root))
}

func testHistorySafety(_ png: Data) throws {
    let fm = FileManager.default
    func exists(_ url: URL) -> Bool { fm.fileExists(atPath:url.path) }
    let m = Mark(tool:.arrow,color:"FF0000",width:3,points:[.zero,CGPoint(x:50,y:60)])
    let second = Mark(tool:.rectangle,color:"333333",width:2,points:[.zero,CGPoint(x:100,y:60)])
    try withStore { store in
        let a = try EditorLease(store)
        precondition(a != nil)
        try withExtendedLifetime(a) {
            let b = try EditorLease(store)
            precondition(b == nil)
            // Other clients can still use the same directory.
            _ = try Store(root:store.root)
        }
    }

    try withStore { store in
        let pad = Pad(store)
        try pad.open(png)
        let old = pad.board!
        try pad.open(png)
        let active = pad.board!
        let current = try Data(contentsOf:store.history)
        let peer = Peer(id:UUID(),pid:getpid(),name:"Dummy",supportsSwitch:true)
        try store.peers.child(peer.id.uuidString).save(peer)
        try pad.setMCPEnabled(true)
        expectError { try pad.publish(to:peer,note:"stale preview",original:true,previewed:old) }
        precondition(pad.requests.isEmpty && pad.board == active)
        try fm.createDirectory(at:store.editing,withIntermediateDirectories:false)
        pad.commit(m)
        precondition(pad.saveProblem != nil && pad.board?.marks == [m])
        pad.commit(second)
        expectError { try pad.show(old) }
        expectError { try pad.open(png) }
        expectError { try pad.publish(to:peer,note:"private",original:true) }
        expectError { try pad.removeHistory(.all) }
        expectError { try pad.prepareToQuit() }
        precondition(pad.board?.id == active.id && pad.recent.count == 2 && pad.requests.isEmpty)
        try fm.removeItem(at:store.editing)
        pad.retrySaving()
        let after = try Data(contentsOf:store.history)
        precondition(pad.saveProblem == nil && after == current && exists(store.editing))
        let resumed = Pad(store)
        precondition(resumed.board == pad.board && resumed.board?.marks == [m,second])
        try pad.prepareToQuit()
        let legacy = try store.history.load([Board].self)
        precondition(legacy.first == pad.board && !exists(store.editing))
        precondition(Pad(store).board == pad.board)
    }
    print("PASS  failed edit, retained revisions, switching, publishing, deletion and quit guards, retry, current-only write, v1 quit")

    try withStore { store in
        let pad = Pad(store)
        try fm.createDirectory(at:store.history,withIntermediateDirectories:false)
        expectError { try pad.open(png) }
        precondition(pad.saveProblem != nil && pad.image != nil && pad.pendingImport != nil)
        pad.commit(m)
        try fm.removeItem(at:store.history)
        pad.retrySaving()
        precondition(pad.pendingImport == nil && pad.saveProblem == nil && Pad(store).board == pad.board)
        let files = try fm.contentsOfDirectory(atPath:store.assets.path)
        precondition(files.count == 1)
    }

    try withStore { store in
        let writer = Pad(store)
        try writer.open(png)
        let stale = Pad(store)
        try writer.open(png)
        stale.commit(m)
        precondition(stale.saveProblem?.conflict == true && Pad(store).recent.count == 2)
        expectError { try stale.removeHistory(.all) }
        try stale.keepConflictCopy()
        let newest = Pad(store)
        precondition(newest.recent.count == 3 && newest.board?.marks == [m])
        precondition(Set(newest.recent.map(\.placement.asset)).count == 3)
        precondition(newest.recent.dropFirst().elementsEqual(writer.recent))
        precondition(stale.saveProblem == nil)
        let another = Pad(store)
        newest.commit(second)
        expectError { try another.removeHistory(.one(another.board!.id)) }
        another.commit(Mark(tool:.pen,color:"FFAABB",width:2,points:[.zero]))
        precondition(another.saveProblem?.conflict == true && Pad(store).board == newest.board)
        let later = Pad(store)
        later.commit(Mark(tool:.pen,color:"00FFFF",width:2,points:[.zero]))
        expectError { try newest.prepareToQuit() }
        precondition(newest.saveProblem?.conflict == true && Pad(store).board == later.board)
    }
    print("PASS  failed import, editor lease, stale saves and deletes, same-ID concurrent edits, independent conflict copy")

    try withStore { store in
        let pad = Pad(store)
        try pad.open(png)
        try pad.open(png)
        pad.commit(m)
        let latest = pad.board
        let broken = Data("[{".utf8)
        try broken.write(to:store.history,options:.atomic)
        let resume = Pad(store)
        precondition(resume.historyProblem != nil && resume.historyStorage.recoveryBoards.first == latest)
        let archive = store.root.child("test-output")
        try fm.createDirectory(at:archive,withIntermediateDirectories:false)
        try resume.recoverHistory(archivingIn:archive)
        let copy = try fm.contentsOfDirectory(at:archive,includingPropertiesForKeys:nil).first!
        let archived = try Data(contentsOf:copy.child("recent.json"))
        precondition(archived == broken && resume.historyProblem == nil && resume.recent.count == 2)
        precondition(Pad(store).board == latest)
        resume.commit(second)
        try resume.removeHistory(.one(latest!.id))
        let fallback = try store.recovery.load([Board].self)
        precondition(fallback == resume.recent && !exists(store.editing))
        try resume.removeHistory(.all)
        precondition(!exists(store.recovery) && !exists(store.editing) && Pad(store).recent.isEmpty)
    }

    try withStore { store in
        let pad = Pad(store)
        try pad.open(png)
        pad.commit(m)
        try pad.prepareToQuit()
        let expected = pad.board!
        let raw = try JSONEncoder().encode(expected)
        var row = try JSONSerialization.jsonObject(with:raw) as! JSON
        var invalid = (row["marks"] as! [JSON])[0]
        invalid["points"] = []
        row["marks"] = [invalid]
        let bad = try JSONSerialization.data(withJSONObject:[row])
        try bad.write(to:store.history,options:.atomic)
        let protected = Pad(store)
        precondition(protected.historyProblem != nil && protected.board == nil)
        precondition(protected.historyStorage.recoveryBoards == [expected])
        expectError { try protected.removeHistory(.all) }
        let unchanged = try Data(contentsOf:store.history)
        precondition(unchanged == bad)
        row["schemaVersion"] = 2
        try JSONSerialization.data(withJSONObject:[row]).write(to:store.history,options:.atomic)
        expectError { try protected.recoverHistory(archivingIn:store.root) }
        let newer = Pad(store)
        precondition(newer.historyProblem != nil && newer.historyStorage.recoveryBoards.isEmpty)
        expectError { try newer.open(png) }
        try raw.write(to:store.editing)
        try store.history.save([expected])
        let invalidDraft = try JSONSerialization.data(withJSONObject:row)
        try invalidDraft.write(to:store.editing)
        precondition(Pad(store).historyStorage.recoveryBoards.isEmpty)
        try Data("broken".utf8).write(to:store.editing)
        let corrupt = Pad(store)
        precondition(corrupt.historyProblem != nil && corrupt.historyStorage.recoveryBoards == [expected])
    }
    print("PASS  metadata repair, pre-repair archive, corrupt edit and points, unsupported versions, deletion purges recovery files")

    try withStore { store in
        let item = Board(width:200,height:120,marks:[m])
        let raw = try JSONEncoder().encode(item)
        let good = try JSONSerialization.jsonObject(with:raw) as! JSON
        var invalid = good
        invalid["id"] = UUID().uuidString
        invalid["width"] = 0
        try JSONSerialization.data(withJSONObject:[invalid,good]).write(to:store.history)
        let partial = Pad(store)
        precondition(partial.historyProblem != nil && partial.historyStorage.recoveryBoards == [item])
        invalid["schemaVersion"] = 999
        try JSONSerialization.data(withJSONObject:[0,good,invalid]).write(to:store.history)
        let unknown = Pad(store)
        precondition(unknown.historyProblem != nil && unknown.historyStorage.recoveryBoards.isEmpty)
        try JSONSerialization.data(withJSONObject:[good,good]).write(to:store.history)
        let duplicates = Pad(store)
        precondition(duplicates.historyProblem != nil && duplicates.recent.isEmpty)
        let shapes = good["marks"] as! [JSON]
        for bad in [["points":[]],["color":"zzzzzz"],["width":-2],["stretch":[0,1]],["tool":"select"]] as [JSON] {
            var row = good
            row["marks"] = [shapes[0].merging(bad){ _,new in new }]
            let data = try JSONSerialization.data(withJSONObject:row)
            expectError { _ = try JSONDecoder().decode(Board.self,from:data) }
        }
    }
    print("PASS  selective recovery, duplicate IDs, invalid dimensions, tools, color, stroke, point count and transform")

    try withStore { store in
        let pad = Pad(store)
        try pad.open(png)
        let working = pad.board!
        try pad.open(png)
        pad.commit(m)
        let missing = pad.board!
        let file = store.asset(missing.placement.asset)
        try fm.removeItem(at:file)
        let recovered = Pad(store)
        precondition(recovered.board == working && recovered.recent.count == 2)
        recovered.commit(second)
        try png.write(to:file)
        let after = Pad(store)
        precondition(after.board?.marks == [second] && after.recent[0] == missing)
    }
    print("PASS  missing image fallback, preserved draft and recovered asset")

    try withStore { store in
        let item = Board(width:200,height:120,marks:[m])
        try png.write(to:store.asset(item.placement.asset))
        try store.history.save([item])
        let legacy = Pad(store)
        precondition(!exists(store.recovery))
        legacy.commit(second)
        precondition(exists(store.recovery))
        let recovered = try store.recovery.load([Board].self)
        precondition(recovered == [item])
        try Data("[".utf8).write(to:store.history)
        let blocked = Pad(store)
        precondition(blocked.historyStorage.recoveryBoards == legacy.recent)
    }
    try withStore { store in
        let pad = Pad(store)
        try pad.open(png)
        let peer = Peer(id:UUID(),pid:getpid(),name:"Demo",supportsSwitch:true)
        try store.peers.child(peer.id.uuidString).save(peer)
        try pad.setMCPEnabled(true)
        try pad.publish(to:peer,note:"revoke on interrupted shutdown",original:false)
        let r = pad.requests.first!
        // Simulate an interrupted disable after the global switch was written.
        try store.root.child("mcp-enabled.json").save(false)
        try pad.setMCPEnabled(true)
        precondition(pad.requests.first?.revoked == true)
        expectError { try store.update(r.id,for:peer) { _,_ in } }
    }
    print("PASS  stale preview, first-edit redundancy and interrupted MCP disable")
}
