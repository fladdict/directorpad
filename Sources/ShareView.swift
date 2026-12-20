import SwiftUI

// The preview, recipient and note belong to this sheet. Opening the setup
// instructions must not lose a draft or silently choose another connection.
struct ShareView: View {
    @ObservedObject var pad: Pad
    @ViewState private var selection: UUID?
    @ViewState private var note = ""
    @ViewState private var original = false
    @ViewState private var error = ""
    @ViewState private var switchError = ""
    @ViewState private var preview: NSImage?
    @ViewState private var previewed: Board?
    @ViewState private var guide = false
    private var chosen: Peer? { pad.peers.first { $0.id == selection } }

    var body: some View {
        Group {
            if guide {
                ConnectView(pad:pad,back:{ guide = false })
            } else {
                AdaptivePanel(pad:pad,title:"AIと共有") { shareForm }
            }
        }
        .onAppear(perform:loadPreview)
        .onChange(of:pad.peers) {
            if selection != nil && chosen == nil {
                selection = nil
                original = false
                error = "選択した接続が終了しました。接続先を選び直してください。"
            }
        }
        .onChange(of:selection) {
            original = false
            if selection != nil { error = "" }
        }
    }

    private func loadPreview() {
        guard preview == nil, let image = pad.image, let board = pad.board else { return }
        note = board.note
        do {
            preview = NSImage(data:try Drawing.export(image,board:board))
            previewed = board
        } catch { self.error = error.localizedDescription }
    }

    private func showGuide() {
        if UserDefaults.standard.string(forKey:AIClient.guideKey) == AIClient.gemini.rawValue {
            UserDefaults.standard.set(AIClient.chatGPT.rawValue,forKey:AIClient.guideKey)
        }
        guide = true
    }

    private var shareForm: some View {
        VStack(alignment:.leading,spacing:12) {
            if let preview {
                Image(nsImage:preview).resizable().scaledToFit()
                    .frame(maxWidth:.infinity,maxHeight:112).frame(height:112)
                    .background(ink.opacity(0.045),in:RoundedRectangle(cornerRadius:10))
                    .clipShape(RoundedRectangle(cornerRadius:10))
                    .accessibilityLabel("共有する注釈付き画像")
            }
            ShareMethod(letter:"A",title:"クリップボードにコピー") {
                CopyForChat(pad:pad,compact:true)
            } content: {
                Text("キャンバスを注釈付きの画像としてコピーします。\nChatGPT・Claude・Gemini などのチャットに **⌘V** で貼り付け、指示を添えて送ります。")
                    .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            }
            ShareMethod(letter:"B",title:"MCPから参照") {
                MCPStatusSwitch(pad:pad,error:$switchError)
            } content: {
                Text("接続したAIアプリが、MCPサーバー経由で共有時点のキャンバスを直接参照できます。")
                    .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                if pad.peers.isEmpty || !pad.mcpEnabled {
                    HStack(spacing:12) {
                        Button("接続方法を見る",action:showGuide)
                        Text(pad.mcpEnabled ? "登録したアプリを開くと、ここに接続先が表示されます。" :
                                "まず連携をオンにして、AIアプリに DirectorPad を登録します。")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                } else {
                    connectedForm
                }
                if let issue = pad.connectionIssue { Text(issue).foregroundStyle(.red) }
                if !switchError.isEmpty { Text(switchError).foregroundStyle(.red) }
                if !error.isEmpty { Text(error).foregroundStyle(.red) }
            }
        }
    }

    private var connectedForm: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                Picker("接続先",selection:$selection) {
                    Text("アプリを選択").tag(nil as UUID?)
                    ForEach(pad.peers) { Text($0.label).tag(Optional($0.id)) }
                }.lineLimit(1)
                Button("接続方法",action:showGuide).buttonStyle(.link)
            }
            TextField("AIへの指示（任意）",text:$note,axis:.vertical)
                .lineLimit(1...4).textFieldStyle(.roundedBorder)
            Toggle("注釈のない元画像も含める",isOn:$original).disabled(chosen == nil)
            Text("画像全体と注釈の座標・文字、指示文は、同じ接続の別のチャットからも参照できます。\n図形で覆っても情報は隠せません。")
                .foregroundStyle(.secondary).font(.callout).lineSpacing(2)
                .fixedSize(horizontal:false,vertical:true)
            HStack(spacing:12) {
                Text("共有後、チャットで「DirectorPad の指示を見て」と依頼します。")
                    .fixedSize(horizontal:false,vertical:true).font(.callout)
                Spacer(minLength:0)
                Button("この内容で共有") {
                    guard let chosen, let previewed else { return }
                    do { try pad.publish(to:chosen,note:note,original:original,previewed:previewed) }
                    catch { self.error = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent).disabled(chosen == nil || preview == nil || pad.saveProblem != nil)
            }
        }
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
