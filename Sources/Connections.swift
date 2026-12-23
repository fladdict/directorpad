import SwiftUI

enum AIClient: String, CaseIterable {
    case chatGPT = "ChatGPT"
    case claude = "Claude"
    case gemini = "Gemini"
    case codex = "Codex"

    static let guideKey = "guide.client"
    var title: String {
        switch self {
        case .chatGPT: return "Mac 版 ChatGPT に DirectorPad を登録"
        case .claude: return "Claude Desktop とつなぐ"
        case .gemini: return "画像を貼り付けて使う"
        case .codex: return "Codex CLI とつなぐ"
        }
    }
    var help: URL {
        switch self {
        case .chatGPT: return URL(string:"https://learn.chatgpt.com/docs/extend/mcp")!
        case .claude: return URL(string:"https://support.claude.com/en/articles/10949351-getting-started-with-local-mcp-servers-on-claude-desktop")!
        case .gemini: return URL(string:"https://support.google.com/gemini/answer/17209137?hl=ja")!
        case .codex: return URL(string:"https://developers.openai.com/codex/mcp/")!
        }
    }
}

struct MCPStatusSwitch: View {
    @ObservedObject var pad: Pad
    @ViewState private var confirmOff = false
    @Binding var error: String

    private var status: (String,Color) {
        if !pad.mcpEnabled { return ("オフ",muted) }
        if pad.peers.isEmpty { return ("接続待ち",.orange) }
        if !pad.peers.contains(where:{ $0.supportsAccess == true }) { return ("再接続が必要",.orange) }
        return ("接続中",.green)
    }

    private func change(_ enabled: Bool) {
        do {
            try pad.setMCPEnabled(enabled)
            error = ""
        } catch { self.error = error.localizedDescription }
    }

    var body: some View {
        HStack(spacing:7) {
            Circle().fill(status.1).frame(width:7,height:7)
            Text(status.0)
                .foregroundStyle(.secondary).font(.callout)
            Toggle("MCP 連携",isOn:Binding(get:{ pad.mcpEnabled },set:{ enabled in
                if !enabled && (pad.requests.contains(where:{ !$0.revoked }) ||
                    AgentApp.allCases.contains(where:{ pad.accessRules[$0].allowsReading })) { confirmOff = true }
                else { change(enabled) }
            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .alert("MCP 連携をオフにしますか？",isPresented:$confirmOff) {
            Button("キャンセル",role:.cancel) {}
            Button("共有を解除してオフにする",role:.destructive) { change(false) }
        } message: {
            Text("現在の共有と「今後も許可」を解除し、返答の受け取りを止めます。保存した作業と受け取った画像は残ります。")
        }
    }
}

struct MCPControl: View {
    @ObservedObject var pad: Pad
    @ViewState private var error = ""

    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Text("MCP 連携").font(.headline)
                Spacer()
                MCPStatusSwitch(pad:pad,error:$error)
            }
            Text("MCPで接続すると、許可したAIアプリが画像と注釈を読み取り、修正後の画像を返せます。")
                .fixedSize(horizontal:false,vertical:true).lineSpacing(2)
            if pad.mcpEnabled {
                Divider().padding(.vertical,4)
                Text("AIアクセス許可").font(.headline)
                ForEach(AgentApp.allCases) { app in
                    HStack(spacing:8) {
                        let connected = pad.peers.contains { $0.application == app && $0.supportsAccess == true }
                        Circle().fill(connected ? Color.green : muted.opacity(0.32))
                            .frame(width:7,height:7).accessibilityHidden(true)
                        Text(app.title).fontWeight(.medium)
                        if connected {
                            Text("接続中").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker(app.title + "のアクセス許可",selection:Binding(
                            get:{ pad.accessRules[app] },
                            set:{ rule in
                                do {
                                    try pad.setAccess(app,to:rule)
                                    error = ""
                                } catch let issue { error = issue.localizedDescription }
                            }
                        )) {
                            ForEach(AccessRule.allCases,id:\.self) { rule in
                                Text(rule.title).tag(rule)
                            }
                        }.labelsHidden().pickerStyle(.menu).frame(width:222)
                    }
                }
                Text("設定は同じアプリのすべてのチャットに適用されます。「開いている画像のみ」では、画像を切り替えるとアクセス対象も変わります。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if pad.peers.contains(where:{ $0.application == nil && $0.supportsAccess == true }) {
                    Text("接続元を確認できないアプリには、依頼ごとに「今回のみ許可」を選べます。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                if pad.peers.contains(where:{ $0.supportsAccess != true }) {
                    Text("旧版の接続があります。AIアプリを再起動してください。Claudeの拡張は新しいものを入れ直してください。")
                        .font(.callout).fixedSize(horizontal:false,vertical:true)
                }
            }
            if let issue = pad.rulesIssue { Text(issue).foregroundStyle(.red) }
            if let issue = pad.connectionIssue { Text(issue).foregroundStyle(.red) }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
        }
        .padding(14).background(ink.opacity(0.045),in:RoundedRectangle(cornerRadius:13))
    }
}

struct CopyForChat: View {
    @ObservedObject var pad: Pad
    var compact = false
    @ViewState private var copied: UUID?
    @ViewState private var issue: String?

    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            Button {
                do {
                    try pad.copyImage()
                    issue = nil
                    let confirmation = UUID()
                    copied = confirmation
                    DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                        if copied == confirmation { copied = nil }
                    }
                } catch { copied = nil; issue = error.localizedDescription }
            } label: {
                Label(copied != nil ? "コピー済み" : compact ? "画像をコピー" : "注釈付き画像をコピー",
                      systemImage:copied != nil ? "checkmark" : "square.on.square")
                    .frame(minWidth:compact ? 96 : 145)
            }
            .buttonStyle(.borderedProminent)
            if let issue { Text(issue).font(.callout).foregroundStyle(.red) }
        }
    }
}

struct ConnectView: View {
    @ObservedObject var pad: Pad
    var back: (() -> Void)?
    @AppStorage(AIClient.guideKey) private var client: AIClient = .chatGPT
    @ViewState private var feedback = ""
    @ViewState private var copied = false
    @ViewState private var copiedField: String?
    private var executable: String { Bundle.main.executableURL!.path }
    private var extensionFile: URL? { Bundle.main.url(forResource:"DirectorPad",withExtension:"mcpb") }
    private var command: String {
        let path = executable.replacingOccurrences(of:"'",with:"'\\''")
        return "codex mcp add directorpad -- '\(path)' --mcp"
    }

    private func openClaude() {
        guard let file = extensionFile else { feedback = "拡張ファイルがありません。アプリを再ビルドしてください。"; return }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.anthropic.claudefordesktop") else {
            feedback = "Claude Desktop が見つかりません。先に Mac 版 Claude をインストールしてください。"
            return
        }
        NSWorkspace.shared.open([file],withApplicationAt:app,configuration:.init()) { _,error in
            DispatchQueue.main.async {
                feedback = error == nil ? "Claude 側で内容を確認してください。" : "開けない場合は「拡張を保存」から手動で追加できます。"
            }
        }
    }

    private func saveExtension() {
        guard let file = extensionFile else { feedback = "拡張ファイルがありません。"; return }
        let save = NSSavePanel()
        save.nameFieldStringValue = "DirectorPad.mcpb"
        if save.runModal() == .OK, let url = save.url {
            do {
                try Data(contentsOf:file).write(to:url,options:.atomic)
                feedback = "保存しました。Claude の拡張機能の設定からこのファイルを選びます。"
            } catch { feedback = error.localizedDescription }
        }
    }

    private func step(_ number:Int,_ label:String) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:10) {
            Text("\(number)").font(.system(size:11,weight:.semibold,design:.rounded))
                .frame(width:20,height:20).background(ink.opacity(0.065),in:Circle())
            Text(label).fixedSize(horizontal:false,vertical:true).lineSpacing(3)
        }
    }

    private func setting(_ name: String, value: String) -> some View {
        HStack(spacing:8) {
            Text(name).font(.callout).frame(width:68,alignment:.leading)
            Text(verbatim:value).textSelection(.enabled)
                .font(.system(size:12,design:.monospaced))
                .fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading)
            Button {
                let clipboard = NSPasteboard.general
                clipboard.clearContents()
                if clipboard.setString(value,forType:.string) {
                    copiedField = name
                    DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                        if copiedField == name { copiedField = nil }
                    }
                }
            } label: {
                Label(copiedField == name ? "コピー済み" : "コピー",
                      systemImage:copiedField == name ? "checkmark" : "doc.on.doc")
                    .frame(width:82)
            }.controlSize(.small).accessibilityLabel("\(name)をコピー")
        }
    }

    private var chatGPTGuide: some View {
        VStack(alignment:.leading,spacing:9) {
            step(1,"上の「MCP 連携」をオンにし、ChatGPT の「設定」→「プラグイン」を開きます。")
            step(2,"画面上部の「MCP」タブで「追加」→「MCPサーバーを追加」を選びます。")
            step(3,"接続方式に「STDIO」を選び、下の値をそれぞれの欄に貼り付けます。")
            VStack(spacing:4) {
                setting("名前",value:"directorpad")
                Divider()
                setting("コマンド",value:executable)
                Divider()
                setting("引数",value:"--mcp")
            }.padding(10).background(ink.opacity(0.04),in:RoundedRectangle(cornerRadius:10))
            step(4,"設定を保存し、再起動の案内が出たら「再起動」を選びます。")
            step(5,"ChatGPTに「DirectorPadで開いている画像を見て」と依頼し、DirectorPadでアクセスを許可します。")
            Text("Web 版やメニューがない場合は、画像をコピーして ⌘V で貼り付けられます。")
                .font(.callout).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal:false,vertical:true)
            if pad.board != nil { CopyForChat(pad:pad) }
        }
    }

    private var manualGuide: some View {
        VStack(alignment:.leading,spacing:11) {
            step(1,"DirectorPad で画面を撮影し、直したい場所を囲みます。")
            step(2,"注釈付き画像をコピーし、\(client.rawValue) のチャットに ⌘V で貼り付けます。")
            step(3,"「赤枠の部分をもう少し大きくして」など、希望を書いて送ります。")
            if pad.board != nil { CopyForChat(pad:pad) }
            Text("AI から画像を受け取ったら、コピーして DirectorPad に ⌘V で貼り付けられます。")
                .font(.callout).fixedSize(horizontal:false,vertical:true)
            Text("Gemini のカスタムアプリにはサーバーの URL が必要です。この Mac 内で動く DirectorPad の MCP は直接登録できません。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).lineSpacing(2)
        }
    }

    private var claudeGuide: some View {
        VStack(alignment:.leading,spacing:10) {
            step(1,"上の MCP 連携をオンにし、下のボタンで拡張を開きます。")
            HStack {
                Button("Claude で拡張を開く",action:openClaude).buttonStyle(.borderedProminent)
                Button("拡張を保存…",action:saveExtension)
            }.padding(.leading,30)
            step(2,"Claude Desktop で内容を確認し、拡張をインストールして有効にします。")
            step(3,"Claudeに「DirectorPadで開いている画像を見て」と依頼し、DirectorPadでアクセスを許可します。")
            Text("開けない場合は拡張を保存し、Claude の設定 → デスクトップアプリ → 拡張機能の管理 → 詳細設定から追加します。組織の設定で制限される場合があります。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).lineSpacing(2)
            if !feedback.isEmpty { Text(feedback).foregroundStyle(.secondary).font(.caption) }
        }
    }

    private var codexGuide: some View {
        VStack(alignment:.leading,spacing:10) {
            step(1,"MCP 連携をオンにします。Codex CLI を使う場合は、ターミナルで次の登録コマンドを実行します。")
            Text(command).textSelection(.enabled).font(.system(size:12,design:.monospaced))
                .padding(10).frame(maxWidth:.infinity,alignment:.leading)
                .background(.black.opacity(0.05),in:RoundedRectangle(cornerRadius:8))
            Button(copied ? "コピーしました" : "コマンドをコピー") {
                let clipboard = NSPasteboard.general
                clipboard.clearContents()
                copied = clipboard.setString(command,forType:.string)
            }
            step(2,"Codex で新しいセッションを開き、上の表示が「接続中」に変わるのを確認します。")
            step(3,"Codexに「DirectorPadの指示を反映して、修正後の画像を返して」と依頼し、DirectorPadでアクセスを許可します。")
        }
    }

    var body: some View {
        AdaptivePanel(pad:pad,title:"AI 接続",back:back) { contents }
    }

    private var contents: some View {
        VStack(alignment:.leading,spacing:15) {
            MCPControl(pad:pad)
            Text("接続方法").font(.headline)
            Picker("使うアプリ",selection:$client) {
                ForEach(AIClient.allCases,id:\.self) { app in Text(app.rawValue).tag(app) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Text(client.title).font(.headline)
                Spacer()
                Link(client == .chatGPT ? "MCP の概要 ↗" : "公式ガイド ↗",destination:client.help).font(.callout)
            }
            Group {
                switch client {
                case .chatGPT: chatGPTGuide
                case .gemini: manualGuide
                case .claude: claudeGuide
                case .codex: codexGuide
                }
            }.frame(maxWidth:.infinity,alignment:.leading).id(client)
            if client != .gemini { Divider() }
            HStack {
                if client == .chatGPT, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.openai.codex") {
                    Button("ChatGPT を開く") {
                        NSWorkspace.shared.openApplication(at:app,configuration:.init())
                    }
                }
                if client != .gemini {
                    Button("接続を再確認",action:pad.refresh)
                    if pad.mcpEnabled && pad.peers.isEmpty {
                        Text("接続先を開くと自動で確認します。").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
        }
    }
}
