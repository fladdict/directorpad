<p align="center">
  <img src="assets/icon.png" width="80" alt="">
</p>

<h1 align="center">DirectorPad</h1>

<p align="center">
  <strong>指差すように、AIに伝える。</strong><br>
  スクリーンショットに赤入れして、修正したい箇所をAIに伝えるMacアプリです。
</p>

<p align="center">
  <a href="#使い方">使い方</a> ·
  <a href="#aiと共有">AIと共有</a> ·
  <a href="https://github.com/fladdict/directorpad/archive/refs/heads/main.zip">ソースを入手（ZIP）</a>
</p>

![DirectorPadの編集画面。赤い矢印と「もう少し大きく」が見出しの「Alpine」を指し、青い操作ガイドが編集方法と共有ボタンを案内しています。](assets/sample.png)

赤い矢印が「どこを」、**「もう少し大きく」** のひと言が「どう直すか」を伝えます。MCP対応のAIアプリが修正版を返すと、DirectorPadで元の画像と見比べて、もう一度赤入れできます。

## 使い方

**v0.1.2 ソース版** · macOS 14以降 · Appleシリコン搭載Macで動作確認済み

### 1. ChatGPTかClaudeにセットアップを頼む

**あなたの操作**　Macの[ChatGPTアプリ](https://help.openai.com/ja-jp/articles/20001275-agentic-tools-in-chatgpt)なら **Codex**、[Claudeアプリ](https://code.claude.com/docs/ja/desktop)なら **Code** タブを開きます。このMacの作業用フォルダを選び、次の文をそのままチャットに送ります。

```text
このアプリを私のMacで使えるようにして、起動してください。
https://github.com/fladdict/directorpad

私の操作が必要なときは、どのアプリで何をすればいいか教えてください。
```

**AIの作業**　AIがこのMacでコマンドを実行できる場合は、ソースコードの取得からビルド、起動までを任せられます。通常のチャットでも、AIに同じ文を送れば、あなたが行う手順を案内してもらえます。

**あなたが確認すること**　macOSが開発ツールのインストールやアクセス許可を求めたら、内容を確認してください。サンプルを試すだけなら、画面収録の許可もMCPの設定も不要です。

<details>
<summary>自分でビルドする方へ（ターミナルでの手順）</summary>

ビルドにはXcodeまたはCommand Line Tools（SwiftとmacOS SDK）とPython 3が必要です。開発ツールが未導入の方は、Macの「ターミナル」で `xcode-select --install` を実行してください。

**Gitを使う方** は「ターミナル」で次の3行を実行します。

```sh
git clone https://github.com/fladdict/directorpad.git
cd directorpad
./build.sh dev
```

**ZIPを使う方** は「ターミナル」で展開先の `build.sh` があるフォルダに移動し、`./build.sh dev` を実行します。

テストが通ると、ビルドスクリプトが同じフォルダの `DirectorPad.app` を起動します。次回からはFinderで直接開けます。

</details>

**更新する方へ**　DirectorPadの各バージョンは保存先を共有します。更新前にアプリを終了し、大切な作業をバックアップしてください。

### 2. サンプルに赤入れする

| 操作する場所 | あなたの操作 |
| --- | --- |
| DirectorPadのメニュー | **ヘルプ → サンプルで試す** で「Alpine」の画面を開きます。 |
| 赤い文字 | 「もう少し大きく」をダブルクリックし、「見出しを1.2倍に」と書き換えます。 |
| 赤い矢印 | 矢印を選び、中央の◇をドラッグしてカーブを調整します。 |
| DirectorPadの右上 | **AIと共有 → 画像をコピー** を押します。 |
| AIチャット | <kbd>⌘V</kbd> で画像を貼り付け、「私が大きくしたいのはどの文字ですか？」と聞きます。 |

AIが「Alpine」と答えたら、赤入れだけで修正箇所が伝わったことがわかります。

**AIに送らずに試したい方** は、コピーしたあと、Macの「プレビュー」で **ファイル → クリップボードから新規作成** を選んでください。コピーした画像には赤入れが残り、青い操作ガイドは写りません。

### 3. 自分の画面に赤入れする

手元の画像を使う方は、ファイルをDirectorPadにドラッグできます。画面を撮りたい方は、次のどちらかを選んでください。

- **DirectorPadで撮影**　左上のカメラか <kbd>⇧⌘2</kbd> で撮影を始め、範囲をドラッグします。macOSの画面収録の許可が必要です。再ビルド後にmacOSが再び許可を求めることがあります。
- **Mac標準のスクリーンショット**　<kbd>⌃⇧⌘4</kbd> で範囲をコピーし、DirectorPadに <kbd>⌘V</kbd> で貼り付けます。DirectorPadへの画面収録の許可は不要です。

あなたが画面下のツールで矢印や文字を書き込むと、DirectorPadは作業を自動保存します。あなたは <kbd>⌘S</kbd> で注釈付きのPNGを書き出したり、左の作業一覧で **複製** を選んで別案を試したりできます。

## AIと共有

あなたが右上の **AIと共有**（<kbd>⌘↩</kbd>）を開くと、DirectorPadが画像全体のプレビューと2つの共有方法を表示します。

<p align="center">
  <img src="assets/share.png" width="590" alt="「AIと共有」の画面。上段のAで注釈付き画像をコピー、下段のBでMCP連携を設定できます。">
</p>

### A　クリップボードにコピー

**あなたの操作**　DirectorPadで **画像をコピー** を押し、ChatGPT、Claude、Geminiなどのチャットに <kbd>⌘V</kbd> で貼り付けます。MCPの設定は不要です。たとえば、上の画像なら次のように頼めます。

> 赤枠のボタンだけ、横幅を1.5倍にしてください。ほかの要素の位置はそのままでお願いします。

AIがチャットに修正版を返したら、あなたはその画像をDirectorPadに貼り付けて次の指示を書き込めます。

### B　MCPから参照

MCPは、AIアプリとほかのツールがデータをやり取りする仕組みです。対応するAIアプリは、画像に加えて注釈の位置や文字、指示文も読み取れます。

**初めて接続する方** は、DirectorPadで **MCPから参照** をオンにして **接続方法を見る** を開きます。案内に沿って、Mac版ChatGPT、Claude Desktop、Codex CLIのいずれかにDirectorPadを登録します。

| 担当 | 接続後の手順 |
| --- | --- |
| あなた | DirectorPadの **AIと共有** で接続先と画像を確認し、**この内容で共有** を押します。 |
| DirectorPad | 共有時点の画像と指示を、選んだ接続先から参照できるようにします。 |
| あなた | 接続先のチャットで「DirectorPadの指示を見て、修正した画像をDirectorPadに返してください」と頼みます。 |
| AIアプリ | 指示を読み取ります。画像の修正と返送に対応していれば、修正版をDirectorPadに返します。 |
| あなた | DirectorPad右上の歯車から **共有と返答** を開き、「共有時」と「返答」を切り替えて見比べます。**返答を開いて赤入れ** で次の指示を書き込めます。 |

## 保存とプライバシー

**DirectorPadが撮影と同時に画像をAIへ送ることはありません。** 図形で覆っても情報は隠せません。画像を共有する方は、見せたくない部分を撮影範囲から外してください。

- **保存先**　DirectorPadは作業をこのMacの `~/Library/Application Support/DirectorPad/` に自動保存します。アプリを削除しても作業は残ります。
- **削除**　あなたは左の作業一覧で **画像を削除** を選ぶと、作業を1件ずつ消せます。全件を削除する場合は、右上の歯車から **保存とプライバシー → 保存した作業をすべて削除** を選びます。
- **送信先**　DirectorPadは作業内容を開発元のサーバーに送りません。AIに渡したデータは共有先のサービスが扱います。あなたが共有を解除しても、相手が取得したコピーは残ります。
- **MCP**　初期設定はオフです。あなたが共有を確定すると、**同じ接続の別のチャット** も画像全体、注釈、指示文、返答先のパスを取得できます。パスにはMacのユーザー名が含まれる場合があります。
- **元画像**　DirectorPadが注釈を入れる前の画像も共有するのは、あなたが **注釈のない元画像も含める** を選んだ場合だけです。

## フィードバック

DirectorPadを試した方は、「赤入れだけで伝わった指示」「言葉で説明し直した箇所」「次の修正でも使ったか」を [Issues](https://github.com/fladdict/directorpad/issues) で教えてください。不具合を報告する方は、macOSのバージョンと再現手順を添え、画像やログから個人名、ファイルパス、認証情報を取り除いてください。

## 開発とライセンス

開発者は `./build.sh test` でアプリを起動せずにビルドとテストを実行できます。このリポジトリには[アプリとMCPサーバー](../Sources/)、[Claude拡張](../Claude/)、[テスト](../Tests/) が含まれます。

コードと同梱サンプルは [MIT License](../LICENSE) で提供しています。

<details>
<summary>サンプル画像の作り方</summary>

[サンプル画像](../Resources/Sample.jpg)は、DirectorPad用に描いた山の風景に架空のWebページを重ねたものです。DirectorPadは赤い囲み、矢印、文字を [編集できる注釈](../Resources/Sample.json) として別に保存しています。

[背景の生成コード](../Scripts/landscape.cjs) は固定シード `802` を使い、8層の山並み、雲、霧、太陽をピクセルごとに描きます。背景だけを再生成したい方は、Node.jsと `sharp` が使える環境で `node Scripts/landscape.cjs > alpine.jpg` を実行してください。通常のビルドにはどちらも不要です。

</details>
