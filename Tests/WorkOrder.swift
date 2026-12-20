import AppKit

func testWorkOrder(_ png: Data) throws {
    let ids = (0..<5).map { _ in UUID() }
    // Check every selection and insertion point, including gaps inside a
    // selected block. Both the dragged rows and their neighbors stay stable.
    for mask in 1..<(1 << ids.count) {
        let selected = Set(ids.indices.filter { mask & (1 << $0) != 0 }.map { ids[$0] })
        let move = WorkMove(order:ids,moving:selected)
        for gap in 0...ids.count {
            var result = move.destination(at:gap)!
            let start = gap - ids.prefix(gap).filter(selected.contains).count
            let block = start..<(start+selected.count)
            precondition(result[block].elementsEqual(ids.filter(selected.contains)))
            result.removeSubrange(block)
            precondition(result == ids.filter { !selected.contains($0) })
        }
        precondition(move.destination(at:-1) == nil && move.destination(at:ids.count+1) == nil)
    }
    precondition(WorkMove(order:ids,moving:[]).destination(at:0) == nil)
    precondition(WorkMove(order:ids,moving:[UUID()]).destination(at:0) == nil)
    print("PASS  all 186 combinations of selection and insertion gap, invalid targets")

    let fm = FileManager.default
    let root = fm.temporaryDirectory.child("WorkOrder-" + UUID().uuidString)
    defer { try? fm.removeItem(at:root) }
    let store = try Store(root:root)
    let pad = Pad(store)
    for _ in 0..<5 { try pad.open(png) }
    let initial = pad.recent
    precondition(initial.allSatisfy { $0.createdAt != nil && $0.updatedAt == $0.createdAt })
    let order = initial.map(\.id)
    try pad.show(initial[1])
    precondition(pad.recent == initial && Pad(store).board == initial[1])
    let mark = Mark(tool:.arrow,color:"1463D6",width:3,points:[.zero,CGPoint(x:58,y:42)])
    pad.commit(mark)
    pad.selection = mark.id
    let canvas = DrawingView(pad)
    canvas.frame = NSRect(x:0,y:0,width:420,height:360)
    canvas.zoomBy(2)
    canvas.panBy(17,8)
    let originalImage = pad.image
    let edited = pad.board!
    precondition(edited.createdAt == initial[1].createdAt && edited.updatedAt! >= edited.createdAt!)
    precondition(edited.revision == 1 && pad.past.count == 1)
    let move = WorkMove(order:order,moving:[order[1],order[3]])
    let expected = [initial[0],initial[2],initial[4],edited,initial[3]]
    try pad.moveWork(move,to:5)
    precondition(pad.recent == expected && pad.board == edited && pad.image === originalImage)
    precondition(pad.selectedMark == mark && canvas.zoom == 2 && canvas.pan == CGPoint(x:17,y:8))
    precondition(pad.past.count == 2 && !fm.fileExists(atPath:store.editing.path))
    let saved = try Data(contentsOf:store.history)
    let rows = try JSONSerialization.jsonObject(with:saved) as! [JSON]
    precondition(rows.indices.filter { rows[$0]["isCurrent"] as? Bool == true } == [3])
    let legacyReader = try JSONDecoder().decode([Board].self,from:saved)
    precondition(legacyReader == expected && Pad(store).board == edited && Pad(store).recent == expected)
    let noChange = WorkMove(order:expected.map(\.id),moving:move.moving)
    try pad.moveWork(noChange,to:4)
    do { try pad.moveWork(move,to:0); preconditionFailure("accepted stale order") }
    catch is HistoryConflict {}
    let unchanged = try Data(contentsOf:store.history)
    precondition(unchanged == saved && pad.past.count == 2)
    pad.undo()
    precondition(pad.recent.map(\.id) == order && pad.board == edited && pad.selectedMark == mark)
    pad.undo()
    precondition(pad.board?.marks == [] && pad.future.count == 2)
    pad.redo()
    let reedited = pad.board!
    pad.redo()
    precondition(pad.board == reedited && reedited.marks == [mark] && pad.recent.map(\.id) == noChange.order)
    precondition(pad.past.count == 2 && pad.future.isEmpty)
    print("PASS  active canvas, viewport, timestamps, v1 reader, no-op, stale drag, mixed annotation and order undo")

    try pad.show(initial[2])
    let beforeEdit = pad.recent
    let checkpoint = try store.history.load(WorkList.self)
    precondition(checkpoint.items == beforeEdit && checkpoint.activeID == initial[2].id)
    pad.commit(mark)
    let draft = try Data(contentsOf:store.editing)
    let resumed = Pad(store)
    precondition(resumed.recent == pad.recent && resumed.board == pad.board && resumed.recent[1] == resumed.board)
    try pad.prepareToQuit()
    precondition(!fm.fileExists(atPath:store.editing.path) && Pad(store).recent == resumed.recent)
    try pad.show(initial[3])
    // A crash after a checkpoint but before redundant draft cleanup must not
    // switch the open image back to the edited row.
    try draft.write(to:store.editing)
    let interrupted = Pad(store)
    precondition(interrupted.board == initial[3] && interrupted.recent == pad.recent)
    try interrupted.prepareToQuit()
    try Data("[".utf8).write(to:store.history)
    let recovering = Pad(store)
    precondition(recovering.historyProblem != nil && recovering.historyStorage.recoveryBoards == pad.recent)
    try recovering.recoverHistory(archivingIn:root)
    precondition(recovering.board == initial[3] && recovering.recent == pad.recent)
    try recovering.open(png)
    precondition(recovering.recent.first == recovering.board && Array(recovering.recent.dropFirst()) == pad.recent)
    print("PASS  non-leading draft, quit, interrupted cleanup, backup recovery, new work first")

    let stale = Pad(store)
    let before = stale.recent
    let change = WorkMove(order:before.map(\.id),moving:[before.last!.id])
    try recovering.moveWork(change,to:0)
    do { try stale.moveWork(change,to:2); preconditionFailure("overwrote a newer list") }
    catch is HistoryConflict {}
    precondition(stale.recent == before && stale.past.isEmpty && Pad(store).recent == recovering.recent)
    try recovering.removeHistory(.one(before[2].id))
    recovering.undo()
    precondition(recovering.recent == before.filter { $0.id != before[2].id })
    recovering.redo()
    precondition(recovering.recent.first == before.last && recovering.recent.count == 5)
    let remaining = Pad(store)
    precondition(remaining.recent == recovering.recent && remaining.board == before[0])
    remaining.commit(mark)
    let lastOrder = recovering.recent
    recovering.undo()
    precondition(recovering.failure != nil && recovering.recent == lastOrder && recovering.past.count == 1)
    precondition(Pad(store).board == remaining.board)
    let obsolete = WorkMove(order:remaining.recent.map(\.id),moving:[remaining.recent.last!.id])
    try remaining.moveWork(obsolete,to:0)
    precondition(remaining.past.count == 2)
    try remaining.removeHistory(.selected(obsolete.moving))
    precondition(remaining.past.count == 1)
    remaining.undo()
    precondition(remaining.board?.marks.isEmpty == true && remaining.recent.count == 4)
    print("PASS  failed move and undo preserve newer files and stacks, deleted rows stay deleted")
}
