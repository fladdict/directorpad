<p align="center">
  <img src="assets/icon.png" width="80" alt="">
</p>

<h1 align="center">DirectorPad</h1>

<p align="center">
  DirectorPadは、スクリーンショットに矢印や文字を書き込むMacアプリです。<br>
  注釈付きの画像をChatGPTやClaudeに貼り付けて、デザインの修正を依頼できます。
</p>

<p align="center">
  <a href="#使い方">使い方</a> ·
  <a href="#aiと共有">AIと共有</a> ·
  <a href="https://github.com/fladdict/directorpad/archive/refs/heads/main.zip">ソースを入手（ZIP）</a>
</p>

![DirectorPadでWebページの見出しに囲み、矢印、コメントを追加した例](assets/sample.png)

## 使い方

v0.1.2（ソースコード配布） · macOS 14以降 · Appleシリコン搭載Macで動作確認済み

### ChatGPTかClaudeでセットアップする

Mac版の[ChatGPT](https://help.openai.com/ja-jp/articles/20001275-agentic-tools-in-chatgpt)では「Codex」、[Claude](https://code.claude.com/docs/ja/desktop)では「Code」タブを開きます。Mac上の作業フォルダを選び、次の文をチャットに送ります。

```text
このMacでDirectorPadを使えるようにして、起動してください。
https://github.com/fladdict/directorpad

私の操作が必要なときは、手順を教えてください。
```

次回からはFinderで `DirectorPad.app` を開けます。

<details>
<summary>AIアプリがMacを操作できない場合の手順（ターミナル）</summary>

ビルドにはPython 3と、XcodeまたはCommand Line Toolsが必要です。開発ツールはターミナルで `xcode-select --install` を実行するとインストールできます。

Gitを使う場合は、ターミナルで次の3行を実行します。

```sh
git clone https://github.com/fladdict/directorpad.git
cd directorpad
./build.sh dev
```

ZIPを使う場合は、展開したフォルダに移動して `./build.sh dev` を実行します。

テストが通ると、ビルドスクリプトが同じフォルダの `DirectorPad.app` を起動します。

</details>

### 画像を開く

| 画像の取り込み方法 | 操作 |
| --- | --- |
| サンプル | DirectorPadのメニューで「ヘルプ」→「サンプルで試す」を選びます。 |
| 画像ファイル | FinderからDirectorPadにファイルをドラッグします。 |
| Macのスクリーンショット | <kbd>⌃⇧⌘4</kbd> で範囲を選び、DirectorPadに <kbd>⌘V</kbd> で貼り付けます。 |
| DirectorPadのカメラ | 左上のカメラをクリックするか <kbd>⇧⌘2</kbd> を押し、撮影範囲をドラッグします。 |

画面収録の許可が必要なのは、DirectorPadのカメラを使うときだけです。再ビルド後にmacOSが再び許可を求めることがあります。

### 画像に修正指示を書き込む

1. DirectorPadの画面下で「矢印」を選び、修正したい箇所に向けてドラッグします。
2. 「文字」を選び、画像上をクリックして修正内容を入力します。

サンプルの注釈を編集するには、<kbd>V</kbd> で「選択」に切り替えます。文字はダブルクリックで書き換えられます。矢印を選んで中央の◇をドラッグすると、カーブを調整できます。

サンプルの青い操作ガイドは、コピーした画像やPNGには入りません。

## AIと共有

DirectorPad右上の「AIと共有」（<kbd>⌘↩</kbd>）を開き、画像全体を確認してください。図形で覆っても情報は隠せません。共有したくない部分は撮影範囲から外してください。

<p align="center">
  <img src="assets/share.png" width="590" alt="DirectorPadの共有画面。画像のプレビュー、画像をコピーするボタン、MCPの設定">
</p>

### チャットに画像を貼り付ける

1. DirectorPadで「画像をコピー」を押します。MCPの設定は不要です。
2. ChatGPT、Claude、Geminiなどのチャットに <kbd>⌘V</kbd> で画像を貼り付け、指示を添えて送信します。

> 赤枠のボタンの幅を1.5倍にしてください。高さは変えないでください。

チャットに届いた修正版は、コピーしてDirectorPadに貼り付けられます。

<details>
<summary>MCPでAIアプリと画像をやり取りする</summary>

MCPで接続すると、AIアプリがDirectorPadから画像と注釈を直接読み取れます。初期設定はオフです。

初回はDirectorPadの「AIと共有」で「MCPから参照」をオンにし、「接続方法を見る」の案内に沿ってAIアプリにDirectorPadを登録します。

共有すると、同じ接続を使う別のチャットも画像全体、注釈の座標と文字、指示文、返答先のパスを取得できます。パスにはMacのユーザー名が含まれる場合があります。元画像は「注釈のない元画像も含める」を選んだときだけ共有されます。

1. DirectorPadの「AIと共有」で接続先を選び、「この内容で共有」を押します。
2. 接続先のチャットで「DirectorPadの指示を確認し、修正版をDirectorPadに返してください」と依頼します。
3. AIアプリが画像を返したら、DirectorPad右上の歯車から「共有と返答」を開き、「共有時」と「返答」を切り替えて比較します。

「返答を開いて赤入れ」で修正版に注釈を追加できます。画像の修正や返送に対応しているかはAIアプリによります。

</details>

## 保存とプライバシー

DirectorPadは作業データをMacの `~/Library/Application Support/DirectorPad/` に自動保存します。アプリを削除してもデータは残ります。更新前にはアプリを終了し、このフォルダをバックアップしてください。

- <kbd>⌘S</kbd> を押すと、注釈付きの画像をPNG形式で保存できます。
- 左の作業一覧で「…」を押すと、「複製」や「画像を削除」を選べます。
- 全件削除する場合は、右上の歯車から「保存とプライバシー」→「保存した作業をすべて削除」を選びます。

DirectorPadは開発元のサーバーに作業データを送りません。撮影した画像をAIに自動送信することもありません。共有したデータは共有先のサービスが扱います。MCPの共有を解除しても、相手が取得したコピーは残ります。

## 不具合の報告

[Issues](https://github.com/fladdict/directorpad/issues) にmacOSのバージョンと再現手順を記載してください。画像やログを添付する場合は、個人名、ファイルパス、認証情報を取り除いてください。

## 開発とライセンス

`./build.sh test` でアプリを起動せずにビルドとテストを実行できます。

[アプリとMCPサーバー](../Sources/) · [Claude拡張](../Claude/) · [テスト](../Tests/)

コードと同梱サンプルのライセンスは [MIT](../LICENSE) です。

<details>
<summary>サンプル画像の出典と背景の再生成</summary>

[サンプル画像](../Resources/Sample.jpg)は、このプロジェクト用に生成した山の風景に架空のWebページを重ねたものです。[注釈データ](../Resources/Sample.json)は画像と別に保存しています。

[背景の生成スクリプト](../Scripts/landscape.cjs)は固定シード `802` を使います。Node.jsと `sharp` がある環境で `node Scripts/landscape.cjs > alpine.jpg` を実行すると背景を再生成できます。通常のビルドにNode.jsと `sharp` は不要です。

</details>
