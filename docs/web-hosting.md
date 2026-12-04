# Daymark Web 版

Web 版は `/` に通常画面、`/demo/` にサンプルデータを使うデモを配信します。この手順では `https://daymark.example.com` を例に使います。設定時は自分の公開先に置き換えてください。

## Linux サーバーで配信する

次のコマンドをソースのルートで実行します。静的ファイルが `build/web/` に生成されます。 [Flutter の Web リリース手順](https://docs.flutter.dev/deployment/web)

```sh
flutter pub get --enforce-lockfile
flutter build web --release --no-pub --no-web-resources-cdn --pwa-strategy=none
```

`packaging/web/nginx-daymark.conf` をコピーし、`server_name`、HTTP から HTTPS への転送先、証明書のパスを自分の環境に合わせます。例では `/var/www/daymark/current` から配信します。新しいビルドは `/var/www/daymark/releases/` に置いてから `current` の参照先を切り替えます。

## Linux に認証とデータ API も置く場合

`packaging/linux/` には Supabase Auth、PostgREST、Google 同期をループバックで待ち受ける構成例があります。使う場合は `create-local-settings.py` と `install-google-credentials.py` に記載されている公開 URL をそろえ、Nginx の HTTPS サーバーブロックに `daymark-public-routes.conf` を読み込ませます。PostgreSQL との接続には Unix ソケットを使います。公開設定ファイルの `realtime` を `false` にすると、Web 版は定期取得と手動同期を使います。

Google Cloud にはログイン用の `https://daymark.example.com/auth/v1/callback` と、同期用の `https://daymark.example.com/functions/v1/google/callback` をそれぞれ登録します。OAuth のクライアント秘密情報とサーバー用の鍵は Linux の `/etc/daymark/` に置きます。Web に配信する接続設定には公開キーを使います。

## ホスト型 Supabase を使う場合

1. [Google 連携の設定手順](google-integration.md) の開発用 Supabase と Google Cloud の設定を行います。
2. Supabase の **Authentication → URL Configuration** で、Site URL に `https://daymark.example.com`、Redirect URLs に `https://daymark.example.com/auth/callback` を登録します。Google Cloud のログイン用 OAuth クライアントのリダイレクト URI には Supabase 側の `/auth/v1/callback` を登録します。 [Supabase のリダイレクト URL](https://supabase.com/docs/guides/auth/redirect-urls)
3. Supabase の Edge Function のシークレット設定に `DAYMARK_WEB_ORIGINS=https://daymark.example.com` を登録し、ソースに含まれる `google` 関数をデプロイします。ローカルでもブラウザーで試す場合は、使用する HTTPS またはループバックのオリジンをカンマ区切りで追加します。 [Supabase Edge Functions の CORS](https://supabase.com/docs/guides/functions/cors)
4. サーバー上の `/var/www/daymark/daymark.connection.json` に `daymark.connection.example.json` の形式で Supabase URL と Publishable Key を設定します。ブラウザから読み取れるファイルなので、OAuth Client Secret、Service Role Key や認証トークンは Supabase 側で管理します。
5. Web 版で Google にログインし、設定から Calendar と Tasks を連携します。各連携を許可すると Daymark に戻ります。テスト用の予定とタスクで作成・編集・削除の反映を両方向から確認します。

## Classroom ブラウザー拡張

`packaging/chrome/classroom/` に Chrome 拡張のソースがあります。別の Daymark サーバーに接続する場合は、`manifest.json` の Daymark 用ホスト権限と `background.mjs` の送信先を自分のサーバーに変更し、Chrome の拡張機能画面でそのフォルダーを読み込みます。同じ URL の `/functions/v1/google/browser-import` が Daymark の Google 関数に届くようにしてください。

Daymark の同期設定で発行した接続コードを拡張に入力し、Classroom の **ToDo → 割り当て済み**を同期元に指定します。指定したページを開いている間、拡張は課題名、締切、元のリンクを定期的に送信します。
