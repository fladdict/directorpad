# DirectorPad

Macの画面や画像に矢印や文字で指示を書き込み、チャットへの貼り付けやローカルMCPでAIと共有できるアプリです。

## 開発版を試す

macOS 14以降で、SwiftとmacOS SDKを含むXcodeまたはCommand Line Tools、Python 3を使います。以下のコマンドはリポジトリのルートで実行します。

- `./build.sh test` でアプリと同梱拡張をビルドし、一時データを使ってテストします。
- `./build.sh dev` でテスト後に開発版を起動します。同じフォルダのDirectorPadが起動中なら再起動します。

「ヘルプ」から「サンプルで試す」を選ぶと、画面収録の許可やAIへの接続なしで編集できます。赤い文字をダブルクリックして書き換え、矢印の中央のひし形をドラッグして曲げられます。右上のコピーボタンで注釈付きの画像全体をコピーできます。

## ファイルの構成

- `Sources/` にアプリとMCPサーバー、`Claude/` に同梱拡張の設定があります。
- `Resources/` にサンプル画像と編集可能な注釈があります。
- `Tests/` にテスト、`Scripts/` に開発用の再起動処理があります。

## ライセンスとサンプル画像

DirectorPadのコードと同梱サンプルは [MIT License](../LICENSE) で提供しています。

[サンプル画像](../Resources/Sample.jpg)は、DirectorPad用に描いた風景に架空のWebページを重ねたものです。[背景の生成コード](../Scripts/landscape.cjs)は固定シード `802` を使い、8層の山並み、雲、霧、太陽をピクセルごとに描きます。赤い囲み・矢印・文字は [編集可能な注釈](../Resources/Sample.json) として別に保存しています。

背景だけを再生成するときは、Node.jsと `sharp` が使える環境で `node Scripts/landscape.cjs > alpine.jpg` を実行します。通常のアプリのビルドにはどちらも不要です。
