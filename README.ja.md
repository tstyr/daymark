# Daymark

Daymark は、予定、タスク、集中タイマー、ノート、暗記学習をまとめて使えるセルフホスト型アプリです。Web・Windows・Android に対応します。

[English](README.md)

![サンプルのタスクと予定を表示した Daymark の「今日」画面](docs/screenshots/today.png)

## Google 連携

- Google アカウントでログインし、Supabase を通じて端末間でデータを同期します。
- Google Calendar と Google Tasks は、選んだ予定やタスクを双方向で同期できます。

## 暗記学習

単語帳を作成するか、外部 AI が生成した [JSON](docs/study-import.md) を取り込んで学習を始められます。[暗記ガイド](docs/study.md) に、フラッシュカード、テスト、自動復習、試験対策とカレンダー連携の使い方をまとめています。

## ローカルで試す

Flutter 3.44.9 と Chrome を用意し、リポジトリのルートで実行します。

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome --target lib/main_demo.dart
```

デモはサンプルデータで動き、Google アカウントやバックエンドの設定は不要です。Windows で起動する場合は `-d windows` を指定します。Android の端末名は `flutter devices` で確認できます。

通常版のエントリーポイントは `lib/main.dart` です。[開発環境の準備](docs/setup.md)、[Web 版のホスティング](docs/web-hosting.md)、[Google 連携](docs/google-integration.md) に設定手順があります。

## ライセンス

Daymark は [MIT ライセンス](LICENSE) で利用できます。同梱するフォントや依存関係にはそれぞれの [ライセンス](docs/assets.md) が適用されます。

[変更履歴](CHANGELOG.md) · [コントリビューション](CONTRIBUTING.md) · [プライバシー](PRIVACY.md) · [セキュリティ](SECURITY.md)
