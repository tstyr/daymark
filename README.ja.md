# Daymark

Daymark はタスク、カレンダー、ノート、集中タイマー、暗記をひとつにまとめたオープンソースのワークスペースです。Web・Windows・Android に対応します。

[English](README.md)

![サンプルのタスクや予定が並ぶ「今日」画面](docs/screenshots/today.png)

[ブラウザーでデモを試す](https://daymark.hakaa.dev/demo/) · [変更履歴](CHANGELOG.md) · [サポート](SUPPORT.md)

デモは架空のデータで動き、ログインやサーバー構築は不要です。Public Alpha のインストーラー配布と、公式ワークスペースの一般開放は公開前の確認中です。

## 主な機能

- タスク、予定、プロジェクト、習慣、締切を管理できます。
- 集中タイマーの記録を残し、ノートや活動統計を確認できます。
- 単語帳、クイズ、間隔を空けた復習、試験計画を作れます。
- 設定済みのサーバーに Google でログインできます。Calendar・Tasks は別の許可が必要で、運用者が連携を一時停止できます。

| プラットフォーム | 公開準備中の利用方法 |
| --- | --- |
| Web | PC やモバイルブラウザーでデモを試せます。 |
| Windows | Windows 10・11 の x64 向けにソースからビルドできます。 |
| Android | Android 8.0 以降の ARM64 向けにソースからビルドできます。 |

## AI 教材の取り込み

暗記画面のプロンプトを任意の AI サービスで使えます。利用許可のある問題集の画像や PDF をそのサービスに渡し、Daymark Study 形式の JSON を生成するよう指示できます。出力の貼り付けや JSON・CSV・TSV の読み込み後、内容を確認してからカードを追加します。Daymark 内での画像解析や AI サービスへの自動送信はありません。[インポート形式とサンプル](docs/study-import.md)

## ソースから動かす

Flutter 3.44.9 と Chrome を用意し、デモを起動します。

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome --target lib/main_demo.dart
```

Windows・Android やログインできる開発環境は [セットアップ手順](docs/setup.md) を参照してください。[配布候補の利用条件と手順](docs/install-alpha.md)も確認できます。

## データとプライバシー

広告やアクセス解析はありません。設定画面から現在のレコードと学習履歴を JSON で保存できます。CSV は一覧用で、データの完全復元には未対応です。[ソフトウェアのプライバシー](PRIVACY.md)

## セルフホストと開発参加

[Web 版のホスティング](docs/web-hosting.md) と [Google 連携](docs/google-integration.md) に沿って独自の環境を用意できます。開発参加は [コントリビューションガイド](CONTRIBUTING.md) を参照してください。

[ロードマップ](ROADMAP.md) · [セキュリティの報告](SECURITY.md)

ソースコードは [MIT ライセンス](LICENSE) で提供します。同梱ライブラリや素材には [各配布元の条件](docs/assets.md) が適用されます。
