# Daymark

Daymark はタスク、カレンダー、ノート、集中タイマー、暗記をひとつにまとめた、無料・広告なしのオープンソースアプリです。Web・Windows・Android で「アカウントなしで始める」を選ぶと、端末に保存してオフラインで利用できます。

[Web デモを試す](https://daymark.hakaa.dev/demo/) · [Public Alpha をダウンロード](https://github.com/tstyr/daymark/releases/tag/v0.3.1-alpha.1) · [English](README.md)

![サンプルのタスクや予定が並ぶ「今日」画面](docs/screenshots/today.png)

[スマートフォン幅の暗記画面](docs/screenshots/workspace-study-mobile.png)

デモでは一時的なサンプルデータを使います。[Local Workspace](docs/local-workspace.md) は空の状態から始まり、作成したデータを端末やブラウザーに保存します。オプションの[公式クラウド](https://daymark.hakaa.dev/)は登録済みテストアカウント向けです。公式環境での Calendar・Tasks 同期は停止中です。

Modular Workspace では、機能管理、インストール可能なWeb版、暗記の差分取り込み、宣言型の拡張機能を追加しています。公開版の仕様は [Android](docs/android.md)、[オフライン](docs/offline.md)、[プラグイン開発](docs/plugin-development.md) を参照してください。

## 主な機能

- タスク、予定、プロジェクト、習慣、締切を管理できます。
- 集中タイマーの記録を残し、ノートや活動統計を確認できます。
- 単語帳、クイズ、間隔を空けた復習、試験計画を作れます。
- 設定済みのサーバーに Google でログインできます。Calendar・Tasks は別の許可が必要で、運用者が連携を一時停止できます。

| プラットフォーム | 利用方法 |
| --- | --- |
| Web | Web/PWA ZIP を HTTPS で配信するか、公開デモを利用できます。インストールしたPWAは初回取得後にオフラインで起動できます。 |
| Windows | Windows 10・11 の x64 向けにポータブル ZIP と MSI を配布しています。どちらも未署名です。 |
| Android | Android 8.0 以降の ARM64 スマートフォン・タブレット向けに署名済み APK を配布しています。 |

## AI 教材の取り込み

暗記画面のプロンプトを任意の AI サービスで使えます。利用許可のある問題集の画像や PDF をそのサービスに渡し、Daymark Study 形式の JSON を生成するよう指示できます。出力の貼り付けや JSON・CSV・TSV の読み込み後、内容を確認してからカードを追加します。Daymark 内での画像解析や AI サービスへの自動送信はありません。[インポート形式とサンプル](docs/study-import.md)

## インストール

**Android**

1. [GitHub Releases](https://github.com/tstyr/daymark/releases/tag/v0.3.1-alpha.1) から `Daymark-0.3.1-alpha.1-Android-arm64.apk` と `SHA256SUMS.txt` をダウンロードし、APK の SHA-256 を一覧と照合します。
2. ブラウザーかファイル管理アプリから APK を開きます。端末から求められた場合は、そのアプリからのインストールを許可します。インストール後は許可をオフに戻せます。
3. 更新は、インストール済みのアプリを残したまま新しい APK を開きます。配布版のアプリ ID は `dev.daymark.daymark` で、更新も同じ鍵で署名します。署名が異なる開発版には上書きできません。開発版を削除する場合は、先に必要なデータを書き出してください。

インストールしたアプリを開き、「アカウントなしで始める」を選びます。

**Windows**

Windows 10・11 の x64 でポータブル ZIP を展開し、DLL やデータフォルダーと同じ場所にある `daymark.exe` を起動します。インストーラーを使う場合は、Windows Sandbox で検証済みのMSI も利用できます。実行ファイルと MSI は未署名のため、Windows が警告を表示する場合があります。照合コマンドは [配布物の手順](docs/install-alpha.md) に記載しています。

## ソースから動かす

Flutter 3.44.9 と Chrome を用意し、通常版を起動します。

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome
```

Windows・Android のビルドやサーバーの設定は [セットアップ手順](docs/setup.md) にあります。

## データとプライバシー

Public Alpha は無料です。広告、有料プラン、アクセス解析はありません。設定画面から現在のレコードと学習履歴を JSON で保存できます。復元できるデータの範囲は[利用ガイド](docs/local-workspace.md)、保存方法は[プライバシーの説明](PRIVACY.md)を参照してください。

## セルフホストと開発参加

[Web 版のホスティング](docs/web-hosting.md) と [Google 連携](docs/google-integration.md) に沿って独自の環境を用意できます。開発参加は [コントリビューションガイド](CONTRIBUTING.md) を参照してください。

[ロードマップ](ROADMAP.md) · [セキュリティの報告](SECURITY.md)

ソースコードは [MIT ライセンス](LICENSE) で提供します。同梱ライブラリや素材には [各配布元の条件](docs/assets.md) が適用されます。
