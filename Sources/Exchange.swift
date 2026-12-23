import SwiftUI

struct Inbox: View {
    @ObservedObject var pad: Pad
    @ViewState var selected: UUID?
    @ViewState var result = false
    @ViewState var preview: NSImage?
    @ViewState var issue = ""
    @ViewState private var note = ""
    var current: Request? { pad.requests.first { $0.id == selected } }

    func view(_ r: Request, result: Bool) {
        selected = r.id
        self.result = result
        preview = nil
        issue = ""
        note = ""
        do {
            let dir = pad.store.folder(r.id)
            let url = dir.child(result ? "result.png" : "marked.png")
            guard let image = NSImage(contentsOf:url) else { throw PadError("画像を開けません。保存先を確認してください。") }
            preview = image
            if !result, let item = try? dir.child("board.json").load(Board.self),
               item.id == r.boardID && item.revision == r.revision { note = item.note }
            if result && !r.opened {
                try pad.store.update(r.id) { item,_ in item.opened = true }
                pad.refresh()
            }
        } catch { issue = error.localizedDescription }
    }
    var body: some View {
        AdaptivePanel(pad:pad,title:"共有と返答") { contents }
    }
    private var contents: some View {
        VStack(alignment:.leading,spacing:14) {
            if let problem = pad.connectionIssue { Text(problem).foregroundStyle(.red) }
            if pad.requests.isEmpty { Text("まだ共有した画像はありません。").padding(.vertical,25) }
            else {
                ScrollView {
                    LazyVStack(spacing:5) {
                        ForEach(pad.requests) { r in
                            Button { view(r,result:r.resultID != nil) } label: {
                                HStack {
                                    Text(r.label).monospaced()
                                    Text(r.peer.label).lineLimit(1)
                                    Spacer()
                                    Text(r.created,style:.time)
                                    Text(!r.revoked && r.resultID == nil && !pad.peers.contains(r.peer) ? "接続終了" : r.status).bold()
                                }.padding(9).background(selected == r.id ? accent.opacity(0.11) : .black.opacity(0.035),in:RoundedRectangle(cornerRadius:7))
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height:115)
            }
            if let r = current {
                HStack {
                    Button("共有時") { view(r,result:false) }.disabled(!result)
                    Button("返答") { view(r,result:true) }.disabled(result || r.resultID == nil)
                    Spacer()
                    Text(r.original ? "元画像を含む" : "元画像なし").foregroundStyle(.secondary)
                    if !r.revoked {
                        Button("共有を解除") {
                            do { try pad.revoke(r); issue = "" }
                            catch { issue = "共有を解除できませんでした。" + error.localizedDescription }
                        }
                    }
                }
                if let preview {
                    Image(nsImage:preview).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:220)
                        .frame(height:220).background(.black.opacity(0.04))
                }
                if !note.isEmpty {
                    ScrollView { Text(note).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                        .frame(height:42)
                }
                if !r.revoked && r.resultID == nil && !pad.peers.contains(r.peer) {
                    Text("接続が終了しました。AIアプリのチャットでもう一度依頼してください。").foregroundStyle(.secondary)
                }
                Text("「共有を解除」はこの依頼にだけ適用されます。アプリのアクセス許可は「AI 接続」で変更できます。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            if let r = current, result, preview != nil {
                Button("返答を開いて赤入れ") {
                    do { try pad.result(r) } catch { issue = error.localizedDescription }
                }.buttonStyle(.borderedProminent).disabled(pad.historyProblem != nil || pad.saveProblem != nil)
                    .frame(maxWidth:.infinity,alignment:.trailing)
            }
        }.onAppear {
            if let r = pad.requests.first(where:{ !$0.opened && $0.resultID != nil }) ?? pad.requests.first {
                view(r,result:r.resultID != nil)
            }
        }
    }
}
