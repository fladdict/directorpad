import SwiftUI

// Only takes space when an action is needed. Successfully saved edits stay quiet.
struct SaveNotice: View {
    @ObservedObject var pad: Pad
    @ViewState private var confirmCopy = false

    var body: some View {
        if let problem = pad.saveProblem {
            HStack(spacing:10) {
                Label("未保存",systemImage:"exclamationmark.triangle.fill")
                    .font(.headline).foregroundStyle(Color(nsColor:.systemBrown))
                Text(problem.conflict ? "ほかで作業一覧が更新されました。" : "空き容量とアクセス権を確認してください。")
                    .fixedSize(horizontal:false,vertical:true).help(problem.detail)
                Spacer(minLength:0)
                Button("PNGで保存…",action:pad.export)
                if problem.conflict {
                    Button("別の作業として保存…") { confirmCopy = true }
                } else {
                    Button("再試行",action:pad.retrySaving)
                }
            }
            .padding(.horizontal,14).padding(.vertical,9)
            .background(Color.orange.opacity(0.14))
            .alert("別の作業として保存しますか？",isPresented:$confirmCopy) {
                Button("キャンセル",role:.cancel) {}
                Button("保存") { pad.attempt { try pad.keepConflictCopy() } }
            } message: {
                Text("最新の作業一覧を読み込み、編集中の画像・注釈・指示文を新しい作業として追加します。共有は引き継ぎません。")
            }
        } else if let issue = pad.maintenanceIssue {
            HStack {
                Text(issue).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button("再試行",action:pad.retrySaving)
            }.padding(10).background(Color.orange.opacity(0.14))
        }
    }
}

struct ProtectedHistory: View {
    @ObservedObject var pad: Pad
    @ViewState private var confirming = false
    private var count: Int { pad.historyStorage.recoveryBoards.count }

    private func chooseArchive() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = true
        picker.message = "復旧前の作業ファイルを退避するフォルダを選んでください。注釈や指示文が含まれます。"
        picker.prompt = "退避して復旧"
        guard picker.runModal() == .OK, let folder = picker.url else { return }
        pad.attempt { try pad.recoverHistory(archivingIn:folder) }
    }

    var body: some View {
        VStack(spacing:16) {
            Image(systemName:"externaldrive.badge.exclamationmark").font(.system(size:34)).foregroundStyle(.orange)
            Text("保存した作業を保護しています").font(.title2.bold())
            Text(pad.historyProblem ?? "").multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            if count > 0 {
                Text("復旧できる作業が \(count) 件あります。直近の変更が含まれない場合があります。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("保存先を確認…") { pad.panel = .storage }
                Button("再読み込み") { pad.reloadHistory(); pad.refresh() }
                if count > 0 {
                    Button("作業を復旧…") { confirming = true }.buttonStyle(.borderedProminent)
                }
            }
        }.frame(maxWidth:490).padding(25)
        .alert("作業を \(count) 件復旧しますか？",isPresented:$confirming) {
            Button("キャンセル",role:.cancel) {}
            Button("退避先を選ぶ…") { chooseArchive() }
        } message: {
            Text("元の作業ファイルを選んだ場所にコピーしてから、読める作業を復旧します。欠けた画像ファイルは戻りません。退避したファイルはアプリで作業を削除しても残ります。")
        }
    }
}
