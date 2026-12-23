import SwiftUI

struct AccessDialog: View {
    let prompt: AccessPrompt
    let preview: NSImage?
    let count: Int
    let decide: (AccessDecision,AccessRule) -> Void
    @ViewState private var scope: AccessRule = .current

    private var client: String { prompt.call.peer.label }
    private var listing: Bool { prompt.call.action == .list }
    private var original: Bool { prompt.call.original }
    private var verified: Bool { prompt.call.peer.application != nil }
    private var title: String {
        if original { return "\(client) に元画像を渡しますか？" }
        if listing { return "\(client) に画像の一覧を見せますか？" }
        return "\(client) に画像へのアクセスを許可しますか？"
    }

    private var explanation: String {
        if original { return "注釈を加える前の画像と、注釈の位置や文字、指示文を渡します。元画像は毎回確認します。" }
        if listing { return "画像の日時やサイズ、注釈の数を確認し、一覧から画像を取得できます。" }
        return "画像と注釈、指示文を読み取り、修正後の画像をDirectorPadに返せます。"
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.center,spacing:13) {
                Image(systemName:verified ? "photo.badge.checkmark" : "questionmark.circle")
                    .font(.system(size:24,weight:.medium)).foregroundStyle(accent)
                    .frame(width:48,height:48)
                    .background(accent.opacity(0.085),in:RoundedRectangle(cornerRadius:13))
                VStack(alignment:.leading,spacing:5) {
                    Text(title).font(.system(size:16,weight:.semibold)).accessibilityAddTraits(.isHeader)
                    Text(explanation).foregroundStyle(.secondary).lineSpacing(2)
                }.fixedSize(horizontal:false,vertical:true)
            }

            if let item = prompt.target, let preview {
                HStack(spacing:13) {
                    Image(nsImage:preview).resizable().scaledToFit()
                        .frame(width:116,height:74)
                        .background(.black.opacity(0.04),in:RoundedRectangle(cornerRadius:6))
                        .clipShape(RoundedRectangle(cornerRadius:6))
                        .accessibilityLabel("対象の画像")
                    VStack(alignment:.leading,spacing:5) {
                        Text(original ? "元画像" : "開いている画像").fontWeight(.medium)
                        Text("\(item.width) × \(item.height) px　注釈 \(item.marks.count) 件")
                            .font(.callout).foregroundStyle(.secondary)
                        if !item.note.isEmpty { Text(item.note).font(.callout).lineLimit(2) }
                    }
                    Spacer(minLength:0)
                }
                .padding(10).background(ink.opacity(0.04),in:RoundedRectangle(cornerRadius:11))
            }

            if !original && (listing || verified) {
                VStack(alignment:.leading,spacing:9) {
                    Text(listing ? "アクセス範囲" : "今後も許可する範囲").fontWeight(.semibold)
                    Picker("アクセス範囲",selection:$scope) {
                        Text(AccessRule.current.title).tag(AccessRule.current)
                        Text("\(AccessRule.all.title)（\(count)枚）").tag(AccessRule.all)
                    }.labelsHidden().pickerStyle(.radioGroup)
                }
            }
            VStack(alignment:.leading,spacing:5) {
                if !verified {
                    Text("接続名「\(prompt.call.peer.name)」のアプリを確認できないため、許可は今回限りです。")
                }
                if !original {
                    if listing {
                        Text("「今回のみ許可」では、一覧とそこから選んだ1枚を渡します。")
                    } else if verified {
                        Text("「今回のみ許可」では、表示中の1枚を渡します。")
                    }
                    if verified {
                        Text(scope == .current
                             ? "「今後も許可」すると、\(client) の他のチャットも、その時点で開いている画像を取得できます。"
                             : "「今後も許可」すると、\(client) の他のチャットも、今後追加する画像を含むすべての画像を取得できます。")
                        Text("許可や拒否の設定は、歯車の「AI 接続」で変更できます。")
                    }
                }
            }.font(.callout).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack(spacing:10) {
                Button("許可しない") { decide(.deny,scope) }
                Spacer(minLength:5)
                if verified && !original {
                    Button("今後も許可") { decide(.always,scope) }
                }
                Button("今回のみ許可") { decide(.once,scope) }
                    .buttonStyle(.borderedProminent)
            }.controlSize(.large)
        }
        .font(.system(size:13)).foregroundStyle(ink).tint(accent)
        .padding(22).frame(width:490).fixedSize(horizontal:false,vertical:true)
        .preferredColorScheme(.light)
    }
}

private final class AccessPanel: NSPanel {
    var cancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { cancel?() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && event.keyCode == 53 {
            cancelOperation(nil)
            return
        }
        super.sendEvent(event)
    }
}

// A request can arrive while the sharing or settings sheet is already open.
// Present over that sheet without dismissing it or losing its pending edits.
final class AccessDialogPresenter {
    private var sheet: NSPanel?
    private var attention: Int?

    func present(_ prompt: AccessPrompt?, pad: Pad) {
        if let attention {
            NSApp.cancelUserAttentionRequest(attention)
            self.attention = nil
        }
        if let sheet {
            sheet.sheetParent?.endSheet(sheet)
            self.sheet = nil
        }
        guard let prompt, let window = pad.window else { return }
        let preview: NSImage?
        if let item = prompt.target {
            if prompt.call.original {
                preview = try? pad.historyImage(item.id).0
            } else {
                preview = (try? pad.historyPNG(item.id)).flatMap(NSImage.init(data:))
            }
            guard preview != nil else {
                pad.decideAccess(prompt,.cancel,scope:.current)
                return
            }
        } else { preview = nil }
        let view = NSHostingView(rootView:AccessDialog(prompt:prompt,preview:preview,count:pad.recent.count) {
            [weak pad] decision, scope in
            pad?.decideAccess(prompt,decision,scope:scope)
        })
        let panel = AccessPanel(contentRect:NSRect(origin:.zero,size:view.fittingSize),
                            styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
        panel.cancel = { [weak pad] in pad?.decideAccess(prompt,.cancel,scope:.current) }
        panel.isReleasedWhenClosed = false
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.appearance = NSAppearance(named:.aqua)
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        sheet = panel
        pad.activate()
        (window.attachedSheet ?? window).beginSheet(panel)
        if !NSApp.isActive { attention = NSApp.requestUserAttention(.informationalRequest) }
    }
}
