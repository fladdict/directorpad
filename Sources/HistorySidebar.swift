import SwiftUI
import ImageIO

// Decode only a small copy of the original. Annotations stay live across edits and undo.
actor HistoryThumbnails {
    static let shared = HistoryThumbnails()
    private let cache = NSCache<NSURL,CGImage>()

    init() {
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    func clear() { cache.removeAllObjects() }

    func load(_ url: URL) -> CGImage? {
        if let cached = cache.object(forKey:url as NSURL) { return cached }
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                  kCGImageSourceCreateThumbnailFromImageAlways:true,
                  kCGImageSourceThumbnailMaxPixelSize:320,
                  kCGImageSourceShouldCacheImmediately:true
              ] as CFDictionary) else { return nil }
        cache.setObject(image,forKey:url as NSURL,cost:image.bytesPerRow * image.height)
        return image
    }
}

// Vary the space reserved for the sidebar, keeping the thumbnails at full width.
// A fresh layout each frame also keeps the AppKit canvas in sync with its edge.
struct HistoryReveal: ViewModifier, Animatable {
    var animatableData: CGFloat

    init(visible: Bool) { animatableData = visible ? HistorySidebar.width : 0 }

    @ViewBuilder func body(content: Content) -> some View {
        if animatableData > 0 {
            content
                .frame(width:min(animatableData,HistorySidebar.width),alignment:.trailing)
                .clipped()
                .contentShape(Rectangle())
                .transition(.identity)
        }
    }
}

struct HistorySidebar: View {
    static let width: CGFloat = 184
    @ObservedObject var pad: Pad
    @ViewState private var deletion: HistoryDeletion?
    var body: some View {
        VStack(spacing:0) {
            Text("作業一覧").font(.system(size:12,weight:.semibold))
                .foregroundStyle(Color(nsColor:NSColor(hex:"5D6065")))
                .padding(.horizontal,16).frame(maxWidth:.infinity,minHeight:38,alignment:.leading)
            HistoryList(pad:pad) { deletion = $0 }
        }.frame(width:Self.width).background(Color(nsColor:NSColor(hex:"F4F4F5")))
            .overlay(alignment:.trailing) { Divider() }
            .alert(deletion?.title ?? "",isPresented:Binding(
                get:{ deletion != nil },set:{ if !$0 { deletion = nil } }
            ),presenting:deletion) { target in
                Button("キャンセル",role:.cancel) {}
                Button("削除",role:.destructive) {
                    pad.attempt { try pad.removeHistory(.selected(target.ids)) }
                }
            } message: { target in
                Text(target.message)
            }
    }
}

struct HistoryDeletion {
    let ids: Set<UUID>
    let includesReply: Bool
    var title: String { ids.count == 1 ? "この画像を削除しますか？" : "\(ids.count)枚の画像を削除しますか？" }
    var message: String {
        let affected = includesReply ? "返答元を含む関連する共有履歴・返答" : "関連する共有履歴・返答"
        return "このMacから対象の画像・注釈・指示文と、\(affected)を削除します。ほかの作業や複製は残ります。取り消せません。"
    }
}

private struct HistoryList: NSViewRepresentable {
    @ObservedObject var pad: Pad
    let onDelete: (HistoryDeletion) -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = HistoryTable(pad:pad,onDelete:onDelete)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        (scroll.documentView as? HistoryTable)?.sync()
    }
}

// Use the native list's range selection, keyboard focus, scrolling and VoiceOver.
// Selecting several rows never turns the canvas into a multi-document editor.
final class HistoryTable: NSTableView, NSTableViewDataSource, NSTableViewDelegate {
    let pad: Pad
    let onDelete: (HistoryDeletion) -> Void
    private var items = [Board]()
    private var activeID: UUID?
    private var syncing = false
    private var press: (row: Int, location: NSPoint)?
    private var drag: WorkDrag? {
        willSet { drag?.stop() }
    }

    init(pad: Pad, onDelete: @escaping (HistoryDeletion) -> Void) {
        self.pad = pad
        self.onDelete = onDelete
        super.init(frame:.zero)
        let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier("thumbnail"))
        column.resizingMask = .autoresizingMask
        column.isEditable = false
        addTableColumn(column)
        columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        headerView = nil
        style = .plain
        backgroundColor = .clear
        focusRingType = .none
        selectionHighlightStyle = .none
        intercellSpacing = .zero
        rowHeight = 110
        allowsColumnResizing = false
        allowsMultipleSelection = true
        allowsEmptySelection = false
        delegate = self
        dataSource = self
        setAccessibilityLabel("作業一覧")
    }

    required init?(coder: NSCoder) { fatalError() }

    var selectedIDs: Set<UUID> {
        Set(selectedRowIndexes.compactMap { items.indices.contains($0) ? items[$0].id : nil })
    }

    func sync(selecting ids: Set<UUID>? = nil, revealActive: Bool = true) {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        let structureChanged = !items.elementsEqual(pad.recent,by:{ $0.id == $1.id })
        let switched = activeID != pad.board?.id
        let selection = ids ?? (structureChanged && !switched ? selectedIDs : [])
        activeID = pad.board?.id
        items = pad.recent
        if structureChanged {
            cancelMove()
            reloadData()
        }
        if switched || structureChanged || ids != nil {
            if let active = items.firstIndex(where:{ $0.id == activeID }) {
                let rows = IndexSet(items.indices.filter { $0 == active || selection.contains(items[$0].id) })
                selectRowIndexes(rows,byExtendingSelection:false)
                if revealActive { scrollRowToVisible(active) }
            } else { deselectAll(nil) }
        }
        updateVisibleCells()
    }

    private func updateVisibleCells() {
        enumerateAvailableRowViews { [self] row, index in
            if items.indices.contains(index), let cell = row.view(atColumn:0) as? HistoryCell {
                configure(cell,at:index)
            }
        }
    }

    private func configure(_ cell: HistoryCell, at row: Int) {
        let item = items[row]
        cell.update(item,table:self,selected:selectedRowIndexes.contains(row),current:activeID == item.id)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        HistoryCell.rowHeight(for:items[row].size)
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = makeView(withIdentifier:HistoryCell.reuseID,owner:self) as? HistoryCell ?? HistoryCell()
        configure(cell,at:row)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !syncing else { return }
        // Keep the open canvas and its undo stack when extending a selection.
        if !selectedRowIndexes.contains(where:{ items.indices.contains($0) && items[$0].id == activeID }),
           let row = selectedRowIndexes.first, items.indices.contains(row) {
            do {
                try pad.show(items[row])
                activeID = pad.board?.id
            } catch {
                sync(selecting:[])
                pad.failure = error.localizedDescription
                return
            }
        }
        updateVisibleCells()
    }

    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        if responder is NSButton { return true }
        return super.validateProposedFirstResponder(responder,for:event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let index = row(at:convert(event.locationInWindow,from:nil))
        guard items.indices.contains(index) else { return nil }
        return actions(for:items[index].id)
    }

    // Used by the app's event monitor before canvas commands, and by AppKit
    // when it dispatches directly to the table. Leave ⌘Return to the menu.
    func handleHistoryKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command,.option,.control,.shift])
        if press != nil {
            if event.keyCode == 53 { cancelMove() }
            return true
        }
        if flags.isEmpty, event.keyCode == 53 || event.keyCode == 36 {
            sync(selecting:[])
            window?.makeFirstResponder(pad.canvas)
            return true
        }
        if [51,117].contains(event.keyCode), flags.isSubset(of:.command) {
            if !event.isARepeat { confirmDeletion(selectedIDs) }
            return true
        }
        return false
    }

    override func keyDown(with event: NSEvent) {
        if !handleHistoryKey(event) { super.keyDown(with:event) }
    }
}

extension HistoryTable {
    // Track plain clicks locally so grabbing a thumbnail never switches the
    // canvas. AppKit still handles modifier selection, menus and keyboard focus.
    override func mouseDown(with event: NSEvent) {
        cancelMove()
        let point = convert(event.locationInWindow,from:nil)
        let index = row(at:point)
        guard items.indices.contains(index),
              event.modifierFlags.intersection([.command,.shift,.control,.option]).isEmpty,
              !(hitTest(convert(point,to:superview)) is NSButton) else {
            super.mouseDown(with:event)
            return
        }
        window?.makeFirstResponder(self)
        press = (index,event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, items.count > 1, pad.historyProblem == nil else { return }
        let location = event.locationInWindow
        if drag == nil {
            guard hypot(location.x-press.location.x,location.y-press.location.y) >= 4 else { return }
            let id = items[press.row].id
            let moving = selectedRowIndexes.contains(press.row) ? selectedIDs : [id]
            let cell = view(atColumn:0,row:press.row,makeIfNecessary:false) as? HistoryCell
            let move = WorkMove(order:items.map(\.id),moving:moving)
            let preview = WorkDrag(move:move,image:cell?.thumbnail)
            addSubview(preview,positioned:.above,relativeTo:nil)
            drag = preview
        }
        drag?.track(location)
    }

    override func mouseUp(with event: NSEvent) {
        guard let press else { return }
        let drag = self.drag
        cancelMove()
        let point = convert(event.locationInWindow,from:nil)
        guard visibleRect.contains(point) else { return }
        if let drag {
            pad.attempt {
                try pad.moveWork(drag.move,to:insertionGap(at:point))
                sync(revealActive:false)
            }
        } else if row(at:point) == press.row {
            selectRowIndexes([press.row],byExtendingSelection:false)
        }
    }

    func insertionGap(at point: NSPoint) -> Int {
        let index = row(at:point)
        guard items.indices.contains(index) else { return point.y <= 0 ? 0 : items.count }
        return point.y < rect(ofRow:index).midY ? index : index + 1
    }

    private func cancelMove() {
        press = nil
        drag = nil
    }

    override func resignFirstResponder() -> Bool {
        cancelMove()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { cancelMove() }
        super.viewWillMove(toWindow:newWindow)
    }
}
