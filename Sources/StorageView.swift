import SwiftUI

struct StorageView: View {
    @ObservedObject var pad: Pad
    @ViewState private var confirming = false
    @ViewState private var storageBytes: Int64?
    @ViewState private var issue: String?

    var body: some View {
        AdaptivePanel(pad:pad,title:"保存とプライバシー") { contents }
    }

    private var contents: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("画像・注釈・指示文・AIからの返答は、このMacに自動保存します。DirectorPadがこれらを開発元のサーバーに送ることはありません。")
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Label("このMacに保存した作業",systemImage:"internaldrive").font(.headline)
                    Spacer()
                    if pad.historyProblem != nil { Text("保護中") }
                    else { Text("\(pad.recent.count) 件") }
                    if let storageBytes {
                        Text("·  " + ByteCountFormatter.string(fromByteCount:storageBytes,countStyle:.file))
                            .foregroundStyle(.secondary)
                    }
                }
                Text((pad.store.root.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                Text("作業一覧と注釈の控えも同じ場所に保存します。作業を削除すると、その控えも消えます。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                if pad.saveProblem != nil { Text("未保存の変更があります。保存してから作業を削除してください。").font(.callout) }
                HStack {
                    Button("Finderで開く") {
                        if !NSWorkspace.shared.open(pad.store.root) { issue = "保存先を開けませんでした。" }
                    }
                    Spacer()
                    Button("保存した作業をすべて削除…",role:.destructive) { confirming = true }
                        .tint(.red)
                        .disabled(pad.historyProblem != nil || pad.saveProblem != nil ||
                                  (pad.recent.isEmpty && pad.requests.isEmpty && !pad.store.hasPendingRemoval && (storageBytes ?? 0) == 0))
                }
            }.padding(14).background(.black.opacity(0.04),in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:5) {
                Text("AI に渡すとき").font(.headline)
                Text("MCPで画像を渡すと、注釈の座標や文字、指示文、返答用のファイルパスも渡ります。パスにはMacのユーザー名が含まれることがあります。アクセス範囲は「AI 接続」で変更できます。")
                Text("MCPで共有した内容や、チャットに貼り付けて送った画像は、相手のサービスで扱われます。こちらで削除しても、相手が取得したコピーは消えません。")
            }
            VStack(alignment:.leading,spacing:5) {
                Text("アプリを削除するとき").font(.headline)
                Text("アプリをゴミ箱に入れても保存した作業は残ります。残したくない場合は先に作業をすべて削除してください。元のファイル、書き出したPNG、設定は残ります。")
            }
            if let issue { Text(issue).foregroundStyle(.red) }
        }.font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
            .task(id:pad.recent.count) {
                let size = await pad.store.historySize()
                if !Task.isCancelled { storageBytes = size }
            }
            .alert("保存した作業をすべて削除しますか？",isPresented:$confirming) {
                Button("キャンセル",role:.cancel) {}
                Button("すべて削除",role:.destructive) {
                    do {
                        try pad.removeHistory(.all)
                        pad.panel = nil
                        pad.notify("このMacに保存した作業を削除しました")
                    } catch { issue = error.localizedDescription }
                }
            } message: {
                Text("保存した全画像・注釈・指示文・共有履歴・返答をこのMacから削除し、共有を解除します。この操作は取り消せません。")
            }
    }
}

extension Store {
    func historySize() async -> Int64? {
        let fm = FileManager.default
        var total = 0
        for dir in [assets,shares] {
            guard let files = fm.enumerator(at:dir,includingPropertiesForKeys:[.fileSizeKey,.isRegularFileKey]) else { return nil }
            while let file = files.nextObject() as? URL {
                if Task.isCancelled { return nil }
                guard let info = try? file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey]) else { return nil }
                if info.isRegularFile == true { total += info.fileSize ?? 0 }
            }
        }
        for file in [history,editing,recovery] where fm.fileExists(atPath:file.path) {
            total += (try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
        }
        if total <= 2 { return 0 }
        return Int64(total)
    }
}
