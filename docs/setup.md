# 開発環境と自己ホスティング

## ローカルビルド

Flutter アーカイブから 3.44.9 stable と Dart 3.12.2 を使用します。Windows は Visual Studio の「C++ によるデスクトップ開発」、MSVC と Windows SDK が必要です。Android は Java 17 以上の JDK、Android SDK、プラットフォームツールと Flutter が指定する Android SDK/NDK を使用します。 `flutter doctor -v` と `flutter doctor --android-licenses` で環境を確認してください。 [Flutter Windows の開発環境](https://docs.flutter.dev/platform-integration/windows/setup) · [Flutter Android の開発環境](https://docs.flutter.dev/platform-integration/android/setup)

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
dart run scripts/prepare_release.dart
flutter build windows --release --no-pub -t lib/main_demo.dart --split-debug-info=build/windows-symbols
flutter build apk --release -t lib/main_demo.dart --target-platform android-arm64 --split-per-abi --split-debug-info=build/android-symbols
flutter build web --release --no-pub --no-web-resources-cdn
deno test --allow-env=SUPABASE_URL,SUPABASE_ANON_KEY,SUPABASE_SERVICE_ROLE_KEY,DAYMARK_GOOGLE_CALENDAR_ENABLED,DAYMARK_GOOGLE_TASKS_ENABLED supabase/functions/google
```

Windows は exe と同梱 DLL、`data/` を同じディレクトリに置きます。デモはアプリ側の変更を終了時に破棄します。配布候補の生成には Python 3.10 以降と `scripts/build_candidate.py` を使用します。Windows の MSI 作成には WiX 5.0.2 と Visual Studio の x64 再頒布 DLL、Android の署名検査には Android SDK の apksigner が必要です。

```sh
python scripts/build_candidate.py web demo candidate/web-demo
python scripts/build_candidate.py windows demo candidate/windows --vc-redist /path/to/x64/Microsoft.VC143.CRT
python scripts/build_candidate.py android demo candidate/android --apksigner /path/to/apksigner
```

正式な APK や AAB の作成では公式設定と `--android-signed` を選び、既存の署名情報を `DAYMARK_ANDROID_KEYSTORE`、`DAYMARK_ANDROID_STORE_PASSWORD`、`DAYMARK_ANDROID_KEY_ALIAS`、`DAYMARK_ANDROID_KEY_PASSWORD` で用意します。Android の未署名候補は検査用です。GitHub で署名する場合は、`android-release` 環境で実行元を main に限定し、レビューを必須にしてから、その環境に署名情報を登録してください。

## Supabase Auth と通常版

1. 自分の開発用 Supabase プロジェクトを用意します。Docker と Supabase CLI を用いる場合はリポジトリのルートから `supabase start`、`supabase db reset`、`supabase test db` の順で実行します。初期設定の Google プロバイダーを有効にするには、開発用に `supabase/config.toml` の `auth.external.google.enabled` を変更し、同設定の環境変数をプロセス環境に供給します。実際のユーザーデータは seed に入れません。
2. 自己ホスト時は自分の Auth、PostgREST、PostgreSQL、Realtime、Edge Runtime を HTTPS で公開し、`supabase/migrations/` を新規データベースに番号順で適用します。JWT の issuer、公開鍵、ゲートウェイと API の URL を一致させます。Realtime で `supabase_realtime` publication を使います。PostgreSQL 17 を想定しています。 [Supabase セルフホスティング](https://supabase.com/docs/guides/self-hosting) · [ローカル開発](https://supabase.com/docs/guides/local-development)
3. Google Cloud の OAuth 同意画面とログイン用のウェブアプリ OAuth クライアントを設定し、承認済みコールバックに Supabase Auth の HTTPS URL `/auth/v1/callback` を登録します。Supabase Auth の Google プロバイダーにクライアント ID と Secret を設定し、メールと匿名などの不要な認証を無効にします。 [Google ログイン設定](https://supabase.com/docs/guides/auth/social-sign-in/auth-google)
4. Supabase の Redirect URLs に `http://127.0.0.1:43837/auth/callback` と `dev.daymark.app://auth/callback` を完全一致で登録します。Windows は認証中のみ 127.0.0.1 のポート 43837 を待ち受けます。Android 通常版は Supabase に HTTPS で接続します。
5. 通常版ではエントリーポイントを `lib/main.dart` にしてビルドし、各運用環境の URL、公開キー、プライバシーと利用条件の公開ページを指定してください。以下の値は架空です。

```sh
flutter run -d windows \
  --dart-define=SUPABASE_URL=https://your-project.example.invalid \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=your_publishable_key \
  --dart-define=DAYMARK_PRIVACY_URL=https://your-project.example.invalid/privacy \
  --dart-define=DAYMARK_TERMS_URL=https://your-project.example.invalid/terms
```

## Calendar と Tasks の追加連携

1. API 連携用の別の OAuth ウェブクライアントを用意し、Calendar API と Tasks API を有効化します。OAuth 同意画面に使用するスコープとテストユーザーを登録します。公開前に Google の OAuth 検証要件も確認します。 [Google OAuth のサーバー認可](https://developers.google.com/identity/protocols/oauth2/web-server) · [Google Cloud の OAuth 同意画面](https://developers.google.com/workspace/guides/configure-oauth-consent)
2. Google OAuth 側の承認済みリダイレクト URI は、Edge Function の公開 HTTPS アドレス `/functions/v1/google/callback` にします。`supabase/functions/google` を自分の検証環境で起動します。関数入口で Supabase の JWT を Auth API に照会します。OAuth コールバックだけは短命の一回限りの state と認可コードで検証します。
3. サーバー側に `DAYMARK_GOOGLE_CLIENT_ID`、`DAYMARK_GOOGLE_CLIENT_SECRET`、`DAYMARK_GOOGLE_REDIRECT_URL`、ランダムに生成した 32 バイトの Base64 形式の `DAYMARK_GOOGLE_TOKEN_KEY` を設定します。Edge Runtime が供給する Supabase URL・公開キー・サーバー専用キーも必要です。暗号鍵はデータベースの外側で管理し、環境が異なる場合は共有しないでください。鍵のローテーションで従来の暗号文を復号できない場合、利用者は Google 連携を再認可します。
4. 通常版を起動して Google でログインし、設定から各サービスの権限を個別に付与して同期します。テスト用カレンダーとタスクリストで読み取り専用データ、更新、削除、再接続、2 端末での競合を確認します。HTTPS アクセスログに OAuth コールバックのクエリ文字列を含めないよう、自分のゲートウェイとプロキシを設定します。

正式に公開する前に、自分の運用条件とプライバシー文面、Google OAuth 検証、認証と同期の実機テスト、署名、Git 履歴と成果物のシークレットスキャンが必要です。

## 0.2.0 への更新

既存環境を更新する場合は、バックアップを取り、先に検証環境で新しいマイグレーションを適用します。これまで取り込んだ課題のタイトル、期日、完了状態は通常タスクとして保持します。旧連携の資格情報は Daymark の DB から除かれ、Google 側の共有認可は維持されます。

マイグレーションの適用後、同じ版の Google 関数とクライアントを配信します。既存の Google ログイン、Calendar、Tasks と暗記の同期を、検証用のアカウントで確認してください。
