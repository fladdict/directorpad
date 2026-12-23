import SwiftUI

// The receiving AI starts the MCP request. No connection or process picker.
struct ShareView: View {
    @ObservedObject var pad: Pad
    @ViewState private var note = ""
    @ViewState private var error = ""
    @ViewState private var preview: NSImage?
    @ViewState private var previewed: Board?
    @ViewState private var guide = false

    var body: some View {
        Group {
            if guide {
                ConnectView(pad:pad,back:{ guide = false })
            } else {
                AdaptivePanel(pad:pad,title:"AIと共有") { shareForm }
            }
        }.onAppear(perform:loadPreview)
    }

    private func loadPreview() {
        guard preview == nil, let image = pad.image, let board = pad.board else { return }
        note = board.note
        do {
            preview = NSImage(data:try Drawing.export(image,board:board))
            previewed = board
        } catch { self.error = error.localizedDescription }
    }

    private func saveNote() {
        guard var board = pad.board, board.id == previewed?.id else {
            error = "画像が変わりました。共有画面を開き直してください。"
            return
        }
        board.note = note
        pad.save(board)
        guard pad.saveProblem == nil else {
            error = "指示文を保存できませんでした。保存先を確認してください。"
            return
        }
        error = ""
        previewed = pad.board
    }

    private func showGuide() {
        if UserDefaults.standard.string(forKey:AIClient.guideKey) == AIClient.gemini.rawValue {
            UserDefaults.standard.set(AIClient.chatGPT.rawValue,forKey:AIClient.guideKey)
        }
        guide = true
    }

    private var configured: [AgentApp] {
        AgentApp.allCases.filter { app in
            pad.accessRules[app] != .ask &&
                pad.peers.contains { $0.application == app && $0.supportsAccess == true }
        }
    }

    private var shareForm: some View {
        VStack(alignment:.leading,spacing:12) {
            if let preview {
                Image(nsImage:preview).resizable().scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:112).frame(height:112)
                    .background(ink.opacity(0.045),in:RoundedRectangle(cornerRadius:10))
                    .accessibilityLabel("共有する注釈付き画像")
            }
            ShareMethod(letter:"A",title:"クリップボードにコピー") {
                CopyForChat(pad:pad,compact:true)
            } content: {
                Text("注釈付きの画像をコピーします。ChatGPT、Claude、Geminiなどのチャットに **⌘V** で貼り付けます。")
                    .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            }
            ShareMethod(letter:"B",title:"MCPでAIに依頼") {
                Button("AI 接続とアクセス許可",action:showGuide)
            } content: {
                if !pad.mcpEnabled {
                    Text("AIアプリから直接画像を取得するには、「AI 接続とアクセス許可」でMCP連携をオンにします。")
                } else if pad.peers.isEmpty {
                    Text("登録したAIアプリを開いてください。初めて使う場合は「AI 接続とアクセス許可」で接続方法を確認できます。")
                } else if pad.peers.allSatisfy({ $0.supportsAccess != true }) {
                    Text("接続先が旧版です。AIアプリを再起動してください。Claudeの場合は拡張も更新します。")
                } else if configured.isEmpty {
                    Text("AIのチャットで「DirectorPadで開いている画像を見て」と依頼します。初回はDirectorPadでアクセスを許可してください。")
                } else {
                    Text("AIのチャットで「DirectorPadで開いている画像を見て」と依頼します。")
                    ForEach(configured) { app in
                        HStack(spacing:8) {
                            Text(app.title).fontWeight(.medium)
                            Text(pad.accessRules[app].title).foregroundStyle(.secondary)
                        }.font(.callout)
                    }
                }
                if pad.mcpEnabled && (pad.peers.contains(where:{ $0.supportsAccess == true }) || !note.isEmpty) {
                    HStack(spacing:8) {
                        TextField("画像と一緒に渡す指示文（任意）",text:$note,axis:.vertical)
                            .lineLimit(1...4).textFieldStyle(.roundedBorder)
                        Button("保存",action:saveNote).disabled(note == previewed?.note)
                    }
                }
                if let issue = pad.connectionIssue { Text(issue).foregroundStyle(.red) }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
        }.fixedSize(horizontal:false,vertical:true)
    }
}

private struct ShareMethod<Action: View, Content: View>: View {
    let letter: String
    let title: String
    @ViewBuilder var action: () -> Action
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:9) {
                Text(letter).font(.system(size:13,weight:.bold,design:.rounded))
                    .foregroundStyle(accent).frame(width:24,height:24)
                    .background(accent.opacity(0.10),in:RoundedRectangle(cornerRadius:7))
                    .accessibilityHidden(true)
                Text(title).font(.system(size:15,weight:.semibold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength:6)
                action()
            }
            content()
        }
        .padding(16).frame(maxWidth:.infinity,alignment:.leading)
        .background(.white,in:RoundedRectangle(cornerRadius:14))
        .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(ink.opacity(0.16)))
        .accessibilityElement(children:.contain)
    }
}
