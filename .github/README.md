<p align="center">
  <img src="assets/icon.png" width="80" alt="">
</p>

<h1 align="center">DirectorPad</h1>

<p align="center">
  DirectorPadは、AIにビジュアルで指示を出すツールです。<br>
  画像に書いた指示を、MCPでAIエージェントに引き渡せます。
</p>

<p align="center">
  <a href="#使い方">使い方</a> ·
  <a href="#aiと共有">AIと共有</a> ·
  <a href="https://github.com/fladdict/directorpad/archive/refs/heads/main.zip">ソースを入手（ZIP）</a>
</p>

![DirectorPadでWebページの見出しの変更を指示した例](assets/sample.png)

## AIへの指示と返答

DirectorPadで修正箇所を指定し、普段使っているチャットでAIエージェントに作業を依頼します。MCPで接続すると、AIエージェントはあなたが許可した画像と指示を読み取り、修正結果をDirectorPadに返せます。

たとえば、Webページのスクリーンショットで見出しを囲み、「文字を20%大きく」と書きます。そのページを編集できるAIエージェントに「DirectorPadで開いている画像の指示を反映して、修正後の画面を返して」と依頼します。

DirectorPadは、AIエージェントが取得した画像と返答を1件の依頼として記録します。元の画面と修正後の画面を見比べ、返ってきた画像に次の指示を書き込めます。

## 使い方

v0.1.3（ソースコード配布） · macOS 14以降 · Appleシリコン搭載Macで動作確認済み

### ChatGPTかClaudeでセットアップする

Mac版の[ChatGPT](https://help.openai.com/ja-jp/articles/20001275-agentic-tools-in-chatgpt)では「Codex」、[Claude](https://code.claude.com/docs/ja/desktop)では「Code」タブを開きます。Mac上の作業フォルダを選び、次の文をチャットに送ります。

```text
このMacでDirectorPadを使えるようにして、起動してください。
https://github.com/fladdict/directorpad

私の操作が必要なときは、手順を教えてください。
```

次回からはFinderで `DirectorPad.app` を開けます。

<details>
<summary>ターミナルでビルドして起動する</summary>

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

DirectorPadのカメラを使うには、macOSで画面収録を許可してください。再ビルド後にmacOSが再び許可を求めることがあります。

### 画像に修正指示を書き込む

1. DirectorPadの画面下で「矢印」を選び、修正したい箇所に向けてドラッグします。
2. 「文字」を選び、画像上をクリックして修正内容を入力します。

サンプルの注釈を編集するには、<kbd>V</kbd> で「選択」に切り替えます。文字はダブルクリックで書き換えられます。矢印を選んで中央の◇をドラッグすると、カーブを調整できます。

## AIと共有

MCPで接続したAIエージェントには、チャットから画像の確認を依頼できます。チャットに直接画像を貼り付ける場合は、DirectorPad右上の「AIと共有」（<kbd>⌘↩</kbd>）から画像をコピーします。

<p align="center">
  <img src="assets/share.png" width="590" alt="DirectorPadの共有画面。画像のプレビュー、画像をコピーするボタン、MCPの設定">
</p>

### MCPでAIエージェントに依頼する

初回はDirectorPad右上の歯車から「AI 接続」を開き、「MCP 連携」をオンにします。「接続方法」で使うAIアプリを選び、画面の手順に沿ってDirectorPadを登録します。

1. DirectorPadで画像を開いたまま、AIアプリのチャットで「DirectorPadで開いている画像を見て」と依頼します。
2. DirectorPadに確認画面が表示されたら、アプリ名と画像を確認します。初めて試すときは「今回のみ許可」を選ぶと、その1枚を渡せます。
3. AIエージェントに修正を依頼します。画像が返ってきたら、DirectorPadの歯車から「共有と返答」を開き、「共有時」と「返答」を切り替えて比較します。

「AIと共有」で指示文を保存すると、AIエージェントは次の取得時に画像と一緒に読み取れます。「返答を開いて赤入れ」を押すと、修正版に次の指示を書き込めます。

### アプリごとにアクセス範囲を選ぶ

<p align="center">
  <img src="assets/access.png" width="490" alt="ChatGPTから画像の取得依頼が届いたときの確認画面。今回のみ許可、今後も許可、許可しないの3つから選べます。">
</p>

「今後も許可」を選ぶと、同じAIアプリのほかのチャットにも設定が適用されます。設定は歯車の「AI 接続」で変更できます。

| 設定 | AIアプリが画像を要求したときの動作 |
| --- | --- |
| 毎回確認（初期設定） | DirectorPadが許可を求めます。 |
| 開いている画像のみ | その時点で開いている1枚を取得できます。画像を切り替えると対象も変わります。 |
| 作業一覧のすべての画像 | 過去の画像と、今後追加する画像の一覧を確認し、指定した画像を取得できます。 |
| 許可しない | DirectorPadが依頼を拒否します。 |

元画像を渡すときは毎回確認します。接続元のアプリを確認できない場合は、依頼ごとに「今回のみ許可」を選べます。

v0.1.2以前から更新した場合は、AIアプリを一度再起動してください。Claudeの拡張を使っている場合は、新しいDirectorPadから拡張を入れ直します。

### チャットに画像を貼り付ける

DirectorPadが画像と書き込みを1枚のPNGにまとめます。

1. DirectorPadの「AIと共有」で「画像をコピー」を押します。
2. ChatGPT、Claude、Geminiなどのチャットに <kbd>⌘V</kbd> で画像を貼り付け、指示を添えて送信します。

チャットに届いた修正版は、コピーしてDirectorPadに貼り付けられます。

## 保存とプライバシー

### 作業データの保存と削除

DirectorPadは作業データをMacの `~/Library/Application Support/DirectorPad/` に自動保存します。アプリを削除してもデータは残ります。更新前にはアプリを終了し、このフォルダをバックアップしてください。

- <kbd>⌘S</kbd> を押すと、注釈付きの画像をPNG形式で保存できます。
- 左の作業一覧で「…」を押すと、「複製」や「画像を削除」を選べます。
- 全件削除する場合は、右上の歯車から「保存とプライバシー」→「保存した作業をすべて削除」を選びます。

### AIに渡すデータ

DirectorPadは作業データを開発元のサーバーに送りません。チャットに添付した画像や、AIエージェントがMCPで取得したデータは、共有先のサービスが扱います。

どちらの方法でも、枠の外を含む画像全体が相手に渡ります。個人情報や機密情報が写る場合は、撮影範囲を調整してください。

<details>
<summary>MCPで共有したデータを参照できる範囲</summary>

MCPの初期設定はオフです。AIエージェントが画像を取得すると、注釈付きの画像全体、矢印や囲みの座標、書き込んだ文字、指示文、返答先のパスが渡ります。パスにはMacのユーザー名が含まれる場合があります。編集後の内容を渡すには、チャットでもう一度画像の確認を依頼します。

AIエージェントが画像の一覧を要求したときは、許可した範囲の日時、寸法、注釈数などが渡ります。一覧に対して「今回のみ許可」を選んだ場合は、AIエージェントが5分以内にその一覧から選んだ1枚まで取得できます。

「共有と返答」の「共有を解除」はその依頼にだけ適用されます。特定のアプリからのアクセスを止めるには「AI 接続」で「許可しない」を選びます。「MCP 連携」をオフにすると、すべての共有と「今後も許可」が解除されます。相手がすでに取得したデータは共有先に残ります。

</details>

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
