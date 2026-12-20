import SwiftUI

// Let AppKit position the navigation control next to the window buttons.
final class WorkspaceToolbar: NSObject, NSToolbarDelegate {
    let hints = ToolbarHints()
    private let pad: Pad
    private let history = NSToolbarItem.Identifier("history")
    private let edit = NSToolbarItem.Identifier("edit")
    private let zoom = NSToolbarItem.Identifier("zoom")
    private let actions = NSToolbarItem.Identifier("actions")

    init(_ pad: Pad) { self.pad = pad }

    func install(on window: NSWindow) {
        let toolbar = NSToolbar(identifier:"Workspace")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.centeredItemIdentifiers = [zoom]
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [history, edit, .flexibleSpace, zoom, .flexibleSpace, actions]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier:id)
        switch id {
        case history:
            item.label = "作業一覧"
            item.isNavigational = true
            item.view = host(HistoryToggle(pad:pad))
        case edit:
            item.label = "撮影と編集"
            item.view = host(EditActions(pad:pad))
        case zoom:
            item.label = "表示倍率"
            item.view = host(ZoomActions(pad:pad,status:pad.zoomStatus))
        case actions:
            item.label = "共有と設定"
            item.view = host(BoardActions(pad:pad))
        default: return nil
        }
        item.isBordered = false
        return item
    }

    private func host(_ content: some View) -> NSView {
        let view = NSHostingView(rootView:content.fixedSize().labelStyle(.titleAndIcon)
            .font(.system(size:13)).foregroundStyle(ink).tint(accent).environmentObject(hints))
        view.sizingOptions = [.intrinsicContentSize]
        return view
    }
}

private extension View {
    func headerHint(_ title: String, _ shortcut: String = "") -> some View {
        background(ToolbarHint(title:title,shortcut:shortcut))
            .accessibilityLabel(title)
            .accessibilityHint(shortcut)
    }
}

private struct HeaderIcon: View {
    let symbol: String
    let title: String
    let shortcut: String
    let action: () -> Void

    init(_ symbol: String, _ title: String, _ shortcut: String = "", action: @escaping () -> Void) {
        self.symbol = symbol
        self.title = title
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action:action) {
            Image(systemName:symbol)
                .font(.system(size:symbol == "camera" ? 16 : 13,weight:.medium))
                .frame(width:32,height:32).contentShape(Rectangle())
        }
        .buttonStyle(.plain).modifier(Rollover())
        .headerHint(title,shortcut)
    }
}

private struct HistoryToggle: View {
    @ObservedObject var pad: Pad
    var body: some View {
        Button { pad.historyVisible.toggle() } label: {
            Image(systemName:"sidebar.left")
                .resizable().scaledToFit().frame(width:15,height:12)
                .frame(width:32,height:32).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(Rollover())
        .headerHint(pad.historyVisible ? "作業一覧を隠す" : "作業一覧を表示","⌃⌘S")
        .disabled(pad.recent.isEmpty || pad.historyProblem != nil)
    }
}

private struct EditActions: View {
    @ObservedObject var pad: Pad
    var body: some View {
        HStack(spacing:4) {
            HeaderIcon("camera","範囲撮影","⇧⌘2",action:pad.capture)
                .foregroundStyle(accent)
            if pad.board != nil && pad.historyProblem == nil {
                HeaderIcon("arrow.uturn.backward","取り消す","⌘Z",action:pad.undo)
                    .disabled(pad.past.isEmpty).padding(.leading,12)
                HeaderIcon("arrow.uturn.forward","やり直す","⇧⌘Z",action:pad.redo)
                    .disabled(pad.future.isEmpty)
            }
        }.padding(.leading,5).disabled(pad.historyProblem != nil)
    }
}

private struct ZoomActions: View {
    @ObservedObject var pad: Pad
    @ObservedObject var status: ZoomStatus

    var body: some View {
        HStack(spacing:1) {
            if pad.board != nil && pad.historyProblem == nil {
                HeaderIcon("minus.magnifyingglass","縮小","⌘−",action:pad.zoomOut)
                    .disabled(!status.canReduce)
                Button(action:pad.fitCanvas) {
                    Text(status.label)
                        .font(.system(size:12,weight:.medium)).monospacedDigit()
                        .frame(width:54,height:32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(Rollover())
                .headerHint("全体を表示","⌘0")
                .accessibilityValue(status.percent.map { "全体表示の\($0)%" } ?? "全体")
                HeaderIcon("plus.magnifyingglass","拡大","⌘＋",action:pad.zoomIn)
                    .disabled(!status.canEnlarge)
            }
        }.frame(width:120,height:32)
    }
}

private struct BoardActions: View {
    @ObservedObject var pad: Pad
    var body: some View {
        HStack(spacing:8) {
            if pad.unseen > 0 {
                Button { pad.panel = .inbox } label: {
                    Label("返答 \(pad.unseen)",systemImage:"tray.and.arrow.down")
                        .fontWeight(.medium).foregroundStyle(accent)
                        .padding(.horizontal,8).frame(height:32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).modifier(Rollover())
                .accessibilityLabel("未読の返答 \(pad.unseen)件")
            }
            if pad.board != nil && pad.historyProblem == nil {
                HeaderIcon("square.on.square","画像をコピー",pad.selectedIDs.isEmpty ? "⌘C" : "",action:pad.copy)
                    .accessibilityLabel("注釈付きで画像全体をコピー")
                Button { pad.panel = .share } label: { Label("AIと共有",systemImage:"arrow.up.forward") }
                    .buttonStyle(ActionStyle()).clipShape(Capsule())
                    .disabled(pad.saveProblem != nil).opacity(pad.saveProblem == nil ? 1 : 0.5)
                    .accessibilityHint(pad.saveProblem == nil ? "共有内容を確認" : "先に保存してください")
            }
            Menu {
                if pad.hasShareHistory {
                    Button { pad.panel = .inbox } label: { Label("共有と返答…",systemImage:"tray") }
                    Divider()
                }
                Button { pad.panel = .connection } label: { Label("AI 接続…",systemImage:"cable.connector") }
                Button(action:pad.openCaptureSettings) { Label("画面収録の設定…",systemImage:"camera") }
                Button { pad.panel = .storage } label: { Label("保存とプライバシー…",systemImage:"lock") }
            } label: {
                Image(systemName:"gearshape").font(.system(size:15,weight:.medium))
                    .frame(width:32,height:32).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(ink)
            .frame(width:32,height:32).contentShape(Rectangle())
            .modifier(Rollover()).headerHint("設定")
        }.padding(.trailing,8)
    }
}
