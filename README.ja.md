# Daymark

Daymark はタスク、カレンダー、ノート、集中タイマー、暗記をひとつにまとめたオープンソースのワークスペースです。Web・Windows・Android に対応します。

[Web デモを試す](https://daymark.hakaa.dev/demo/) · [Public Alpha をダウンロード](https://github.com/tstyr/daymark/releases/tag/v0.2.1-alpha.1) · [English](README.md)

![サンプルのタスクや予定が並ぶ「今日」画面](docs/screenshots/today.png)

デモは架空のデータで動き、ログインやサーバー構築は不要です。[公式ワークスペース](https://daymark.hakaa.dev/) は登録済みのテストアカウント向けに同じ Alpha 版を提供しています。公式環境での Calendar・Tasks 同期は停止中です。

## 主な機能

- タスク、予定、プロジェクト、習慣、締切を管理できます。
- 集中タイマーの記録を残し、ノートや活動統計を確認できます。
- 単語帳、クイズ、間隔を空けた復習、試験計画を作れます。
- 設定済みのサーバーに Google でログインできます。Calendar・Tasks は別の許可が必要で、運用者が連携を一時停止できます。

| プラットフォーム | 利用方法 |
| --- | --- |
| Web | PC やモバイルブラウザーでデモを試せます。 |
| Windows | Windows 10・11 の x64 向けに未署名のポータブルデモを配布しています。 |
| Android | Android 8.0 以降の ARM64 向けにソースからビルドできます。署名済み APK は準備中です。 |

## AI 教材の取り込み

暗記画面のプロンプトを任意の AI サービスで使えます。利用許可のある問題集の画像や PDF をそのサービスに渡し、Daymark Study 形式の JSON を生成するよう指示できます。出力の貼り付けや JSON・CSV・TSV の読み込み後、内容を確認してからカードを追加します。Daymark 内での画像解析や AI サービスへの自動送信はありません。[インポート形式とサンプル](docs/study-import.md)

## ソースから動かす

Flutter 3.44.9 と Chrome を用意し、デモを起動します。

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome --target lib/main_demo.dart
```

Windows のポータブルデモは ZIP を展開し、DLL やデータフォルダーと同じ場所にある `daymark.exe` を起動します。チェックサムと署名の情報は [配布物の手順](docs/install-alpha.md) を参照してください。Windows・Android のビルドやサーバーの設定は [セットアップ手順](docs/setup.md) にあります。

## データとプライバシー

広告やアクセス解析はありません。設定画面から現在のレコードと学習履歴を JSON で保存できます。CSV は一覧用で、データの完全復元には未対応です。[ソフトウェアのプライバシー](PRIVACY.md)

## セルフホストと開発参加

[Web 版のホスティング](docs/web-hosting.md) と [Google 連携](docs/google-integration.md) に沿って独自の環境を用意できます。開発参加は [コントリビューションガイド](CONTRIBUTING.md) を参照してください。

[ロードマップ](ROADMAP.md) · [セキュリティの報告](SECURITY.md)

ソースコードは [MIT ライセンス](LICENSE) で提供します。同梱ライブラリや素材には [各配布元の条件](docs/assets.md) が適用されます。
