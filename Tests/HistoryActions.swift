import SwiftUI

// Native table tracking expects a key window. Keep it entirely offscreen and
// send the synthetic mouse-up to this process only.
private final class HistoryTestWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
}

func testThumbnailLayout() throws {
    let root = FileManager.default.temporaryDirectory.child("PadThumbnails-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:root) }
    let pad = Pad(try Store(root:root))
    for (w,h) in [(320,180),(90,360),(800,40),(200,200)] {
        let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        try pad.open(Raster.png(ctx.makeImage()!))
    }
    let window = HistoryTestWindow(contentRect:CGRect(x:0,y:0,width:HistorySidebar.width,height:600),
                                   styleMask:.titled,backing:.buffered,defer:false)
    let table = HistoryTable(pad:pad) { _ in }
    let scroll = NSScrollView()
    scroll.documentView = table
    window.contentView = scroll
    let active = pad.board!.id

    func check(_ heights: [CGFloat]) {
        table.sync()
        scroll.layoutSubtreeIfNeeded()
        precondition(table.selectedIDs == [active])
        for (i,board) in pad.recent.enumerated() {
            let row = table.rect(ofRow:i)
            precondition(row.height == heights[i])
            precondition(table.insertionGap(at:CGPoint(x:row.midX,y:row.midY-1)) == i)
            precondition(table.insertionGap(at:row.center) == i+1)
            let cell = table.view(atColumn:0,row:i,makeIfNecessary:true) as! HistoryCell
            cell.layoutSubtreeIfNeeded()
            let thumb = cell.thumbnailFrame
            precondition(abs(thumb.width/board.size.width-thumb.height/board.size.height) < 0.0001)
            precondition(thumb.width <= 151 && thumb.height <= 145)
            precondition(cell.bounds.contains(thumb.insetBy(dx:-4,dy:-4)))
            precondition(cell.bounds.contains(cell.more.frame) && cell.more.frame.width == 26)
        }
    }
    check([164,76,164,104])
    try pad.moveWork(WorkMove(order:pad.recent.map(\.id),moving:[active]),to:4)
    check([76,164,104,164])
    pad.undo()
    check([164,76,164,104])
    print("PASS  thumbnail aspect ratios, menu targets, insertion gaps and row heights after reorder and undo")
}

func testHistoryActions(_ png: Data) throws {
    let root = FileManager.default.temporaryDirectory.child("PadRows-" + UUID().uuidString)
    let store = try Store(root:root)
    let pad = Pad(store)
    let fm = FileManager.default
    let pref = UserDefaults.standard.object(forKey:"historyVisible")
    defer {
        UserDefaults.standard.set(pref,forKey:"historyVisible")
        try? fm.removeItem(at:root)
    }
    pad.historyVisible = true
    let mark = Mark(tool:.arrow,color:"FF0000",width:3,points:[.zero,CGPoint(x:40,y:30)])
    try pad.open(png)
    let first = pad.board!
    try pad.open(png,source:UUID())
    pad.commit(mark)
    let peer = Peer(id:UUID(),pid:getpid(),name:"Local Test",supportsSwitch:true)
    try store.peers.child(peer.id.uuidString).save(peer)
    try pad.setMCPEnabled(true)
    try pad.publish(to:peer,note:"元の指示",original:true)
    let source = pad.board!
    let request = pad.requests[0]
    let snapshot = store.folder(request.id).child("board.json")
    let frozen = try Data(contentsOf:snapshot)
    let shared = try JSONSerialization.jsonObject(with:frozen) as! JSON
    precondition(shared["isCurrent"] == nil && shared["createdAt"] == nil && shared["updatedAt"] == nil)
    try pad.open(png)
    let plain = pad.board!
    try pad.open(png)
    pad.commit(mark)
    let active = pad.board!
    let order = pad.recent.map(\.id)
    var deletion: HistoryDeletion?
    let window = HistoryTestWindow(contentRect:CGRect(x:0,y:0,width:184,height:468),styleMask:.titled,
                                   backing:.buffered,defer:false)
    let scroll = NSScrollView()
    let view = HistoryTable(pad:pad) { deletion = $0 }
    scroll.documentView = view
    window.contentView = scroll
    pad.window = window
    view.sync()
    window.makeFirstResponder(view)
    window.contentView?.layoutSubtreeIfNeeded()
    precondition(pad.focusedHistory === view && view.selectedIDs == [active.id])
    func event(_ row: Int, _ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = [],
               dx: CGFloat = 0, dy: CGFloat = 0) -> NSEvent {
        let center = view.rect(ofRow:row).center
        let loc = view.convert(CGPoint(x:center.x+dx,y:center.y+dy),to:nil)
        return NSEvent.mouseEvent(with:type,location:loc,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,
                                 windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
    }
    func click(_ row: Int, _ flags: NSEvent.ModifierFlags = []) {
        let down = event(row,.leftMouseDown,flags)
        NSApp.postEvent(event(row,.leftMouseUp,flags),atStart:true)
        view.mouseDown(with:down)
        // Consume any mouse-up that AppKit didn't track inside mouseDown.
        if let up = NSApp.nextEvent(matching:.leftMouseUp,until:nil,inMode:.default,dequeue:true) {
            view.mouseUp(with:up)
        }
        view.sync()
    }
    func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) {
        let down = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:window.windowNumber,
                                   context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
        view.keyDown(with:down)
    }
    let cell = view.view(atColumn:0,row:1,makeIfNecessary:true) as! HistoryCell
    precondition(cell.accessibilityCustomActions()?.first?.name == "画像の操作を表示")
    precondition(view.accessibilityLabel() == "作業一覧")
    precondition(view.insertionGap(at:CGPoint(x:24,y:0)) == 0)
    precondition(view.insertionGap(at:CGPoint(x:24,y:54)) == 0)
    precondition(view.insertionGap(at:CGPoint(x:24,y:55)) == 1)
    precondition(view.insertionGap(at:CGPoint(x:24,y:435)) == 4)
    precondition(view.insertionGap(at:CGPoint(x:24,y:459)) == 4)
    cell.mouseEntered(with:event(1,.mouseMoved))
    precondition(!cell.more.isHidden && cell.more.image != nil)
    cell.mouseExited(with:event(1,.mouseMoved))
    precondition(cell.more.isHidden)
    let onPlain = view.menu(for:event(1,.rightMouseDown))!
    let more = view.actions(for:plain.id)!
    precondition(onPlain.items.map(\.title) == more.items.map(\.title))
    precondition(onPlain.items.filter { !$0.isSeparatorItem }.map(\.title)
                 == ["画像をコピー","PNGで保存…","複製","注釈をすべて消す","画像を削除…"])
    precondition(onPlain.item(withTitle:"注釈をすべて消す")?.isEnabled == false)
    onPlain.performActionForItem(at:onPlain.indexOfItem(withTitle:"画像を削除…"))
    precondition(deletion?.ids == [plain.id] && deletion?.includesReply == false)
    precondition(pad.recent.map(\.id) == order && pad.board == active && pad.past.count == 1)
    click(1)
    precondition(view.selectedIDs == [plain.id] && pad.board == plain)
    click(3,[.command])
    precondition(view.selectedIDs == [plain.id,first.id] && pad.board == plain)
    // The second member can be grabbed without opening it or losing either selection.
    let selected = view.selectedIDs
    func startDrag() {
        view.mouseDown(with:event(3,.leftMouseDown))
        view.mouseDragged(with:event(3,.leftMouseDragged,dy:2))
        precondition(!view.subviews.contains { $0 is WorkDrag })
        view.mouseDragged(with:event(0,.leftMouseDragged,dy:-20))
        precondition(view.subviews.contains { $0 is WorkDrag && !$0.isHidden })
        precondition(view.selectedIDs == selected && pad.recent.map(\.id) == order)
    }
    startDrag()
    key(53,"\u{1b}")
    view.mouseUp(with:event(0,.leftMouseUp,dy:-20))
    precondition(!view.subviews.contains { $0 is WorkDrag } && view.selectedIDs == selected && pad.past.isEmpty)
    startDrag()
    view.mouseUp(with:event(0,.leftMouseUp,dx:200))
    precondition(pad.recent.map(\.id) == order && view.selectedIDs == selected && pad.past.isEmpty)
    startDrag()
    view.mouseUp(with:event(0,.leftMouseUp,dy:-20))
    precondition(pad.recent == [plain,first,active,source] && pad.board == plain)
    precondition(view.selectedIDs == selected && view.selectedRowIndexes == [0,1] && pad.past.count == 1)
    pad.undo()
    view.sync()
    precondition(view.selectedIDs == selected && pad.recent.map(\.id) == order)
    view.mouseDown(with:event(0,.leftMouseDown))
    view.mouseDragged(with:event(3,.leftMouseDragged,dy:30))
    view.mouseUp(with:event(3,.leftMouseUp,dy:30))
    precondition(pad.recent == [plain,source,first,active] && view.selectedIDs == selected && pad.board == plain)
    pad.undo()
    view.sync()
    // A held drag scrolls a long list, then stops immediately on cancellation.
    window.setContentSize(NSSize(width:184,height:220))
    window.contentView?.layoutSubtreeIfNeeded()
    view.scrollRowToVisible(0)
    view.mouseDown(with:event(1,.leftMouseDown))
    view.mouseDragged(with:event(1,.leftMouseDragged,dy:52))
    RunLoop.current.run(until:Date().addingTimeInterval(0.15))
    let offset = view.visibleRect.minY
    precondition(offset > 0 && view.selectedIDs == selected)
    key(53,"\u{1b}")
    RunLoop.current.run(until:Date().addingTimeInterval(0.08))
    precondition(view.visibleRect.minY == offset && !view.subviews.contains { $0 is WorkDrag })
    window.setContentSize(NSSize(width:184,height:468))
    window.contentView?.layoutSubtreeIfNeeded()
    view.scrollRowToVisible(0)
    print("PASS  drag threshold, auto-scroll, Escape, outside release, multi-row and unselected moves, selection after undo")
    click(3,[.command])
    precondition(view.selectedIDs == [plain.id] && pad.board == plain)
    click(3,[.shift])
    precondition(view.selectedIDs == [plain.id,source.id,first.id])
    key(51,"\u{7f}")
    precondition(deletion?.ids == view.selectedIDs && deletion?.includesReply == true)
    precondition(pad.recent.map(\.id) == order)
    click(1)
    precondition(view.selectedIDs == [plain.id])
    key(125,"\u{f701}",[.function,.numericPad])
    precondition(pad.board == source && view.selectedIDs == [source.id])
    view.selectAll(nil)
    precondition(view.selectedIDs == Set(order) && pad.board == source)
    let share = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,
        windowNumber:window.windowNumber,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",
        isARepeat:false,keyCode:36)!
    precondition(!view.handleHistoryKey(share) && view.selectedIDs == Set(order) && pad.focusedHistory === view)
    key(53,"\u{1b}")
    precondition(view.selectedIDs == [source.id] && pad.focusedHistory == nil)
    print("PASS  native history clicks, Command toggle, Shift range, arrows, Select All, Escape, scoped menu and deletion prompt")

    // Render both copy targets without access to the system pasteboard.
    let plainBytes = try pad.historyPNG(plain.id)
    let markedBytes = try pad.historyPNG(active.id)
    precondition(markedBytes != plainBytes && pad.board == source)
    let menu = view.actions(for:source.id)!
    menu.performActionForItem(at:menu.indexOfItem(withTitle:"複製"))
    let copy = pad.board!
    precondition(copy.id != source.id && copy.placement.id != source.placement.id && copy.sourceRequest == nil)
    precondition(copy.placement.asset == source.placement.asset && copy.note == source.note && copy.revision == 0)
    precondition(copy.marks[0].id != source.marks[0].id && copy.marks[0].points == mark.points)
    precondition(view.selectedIDs == [copy.id] && pad.recent == [active,plain,source,copy,first])
    precondition(pad.requests == [request] && Pad(store).board == copy)
    pad.selection = copy.marks[0].id
    let clear = view.actions(for:copy.id)!
    clear.performActionForItem(at:clear.indexOfItem(withTitle:"注釈をすべて消す"))
    precondition(pad.board?.marks.isEmpty == true && pad.selectedIDs.isEmpty && pad.board?.note == source.note)
    precondition(pad.recent.contains(source) && pad.past.count == 1)
    pad.undo()
    precondition(pad.board?.marks == copy.marks)
    pad.redo()
    precondition(pad.board?.marks.isEmpty == true)
    try pad.removeHistory(.one(copy.id))
    view.sync()
    precondition(pad.board == first && pad.requests == [request] && pad.recent.contains(source))
    precondition(fm.fileExists(atPath:store.asset(source.placement.asset).path))
    print("PASS  thumbnail-specific PNG, independent duplicate, single clear, undo, redo, shared PNG lifetime")

    view.selectRowIndexes([0,2],byExtendingSelection:false)
    let ids: Set<UUID> = [active.id,source.id]
    precondition(view.selectedIDs == ids)
    let outside = view.actions(for:plain.id)!
    precondition(outside.item(withTitle:"画像を削除…") != nil && view.selectedIDs == ids)
    let menuMany = view.actions(for:source.id)!
    precondition(menuMany.items.filter { !$0.isSeparatorItem }.map(\.title)
                 == ["2枚を複製","2枚の注釈をすべて消す","2枚の画像を削除…"])
    let second = Mark(tool:.rectangle,color:"333333",width:2,points:[.zero,CGPoint(x:100,y:60)])
    pad.commit(second)
    precondition(fm.fileExists(atPath:store.editing.path))
    menuMany.performActionForItem(at:menuMany.indexOfItem(withTitle:"2枚の注釈をすべて消す"))
    precondition(pad.board?.id == active.id && pad.recent.allSatisfy { $0.marks.isEmpty })
    precondition(pad.past.count == 2 && !fm.fileExists(atPath:store.editing.path))
    let restored = Pad(store)
    precondition(restored.recent == pad.recent && restored.recent[2].note == "元の指示")
    let afterClear = try Data(contentsOf:snapshot)
    precondition(afterClear == frozen && pad.requests == [request])
    pad.undo()
    precondition(pad.board?.marks == [mark,second] && pad.recent[2].marks == [mark])
    pad.redo()
    precondition(Pad(store).recent.allSatisfy { $0.marks.isEmpty })
    pad.undo()
    view.sync()
    menuMany.performActionForItem(at:menuMany.indexOfItem(withTitle:"2枚を複製"))
    let copies = [pad.recent[1],pad.recent[4]]
    precondition(pad.recent.map(\.id) == [active.id,copies[0].id,plain.id,source.id,copies[1].id,first.id])
    precondition(view.selectedIDs == Set(copies.map(\.id)) && view.selectedIDs.isDisjoint(with:ids))
    precondition(copies.map(\.placement.asset) == [active.placement.asset,source.placement.asset])
    precondition(copies.allSatisfy { $0.sourceRequest == nil } && pad.requests == [request])
    try pad.removeHistory(.selected(ids))
    precondition(pad.requests.isEmpty && !fm.fileExists(atPath:snapshot.path))
    precondition(Pad(store).recent == [copies[0],plain,copies[1],first])
    try pad.show(plain)
    try pad.removeHistory(.one(plain.id))
    precondition(pad.board == copies.last && Pad(store).board == copies.last)
    try pad.show(first)
    try pad.removeHistory(.one(first.id))
    precondition(pad.board == copies.last && Pad(store).board == copies.last)
    print("PASS  batch clear/undo/redo, draft checkpoint, unchanged shared snapshot, multi-duplicate, selective cleanup and neighbor")

    let copyIDs = Set(copies.map(\.id))
    try pad.clearHistoryMarks(copyIDs)
    try pad.removeHistory(.one(copies[0].id))
    pad.undo()
    precondition(pad.board?.marks == copies[1].marks && pad.recent.count == 1)
    let other = Pad(store)
    other.commit(second)
    let before = pad.board
    do { try pad.duplicateHistory([copies[1].id]); preconditionFailure("overwrote a concurrent edit") }
    catch is HistoryConflict {}
    precondition(pad.board == before && pad.recent.count == 1 && Pad(store).board == other.board)
    do { try pad.clearHistoryMarks(copyIDs); preconditionFailure("used stale targets") }
    catch is PadError {}
    try other.removeHistory(.one(copies[1].id))
    precondition(!fm.fileExists(atPath:store.asset(source.placement.asset).path))
    print("PASS  no resurrection after partial removal, conflict-safe duplication, stale menu rejection and final asset cleanup")
}
