# Daymark

Daymark は、予定、タスク、習慣、Markdown ノートをまとめて管理するアプリです。Web・Windows・Android で使えます。作業時間はポモドーロ、ストップウォッチ、カウントダウン、Flowtime で記録できます。

[English](README.md)

![サンプルのタスクと予定を表示した Daymark の「今日」画面](docs/screenshots/today.png)

## Google 連携

- Google アカウントでログインし、Supabase を通じて端末間でデータを同期します。
- Google Calendar と Google Tasks は、選んだ予定やタスクを双方向で同期できます。
- Google Classroom の課題を取り込み、締切や提出状況を確認できます。Drive 連携を追加すると、課題に添付された PDF をプレビューできます。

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
