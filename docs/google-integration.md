# Daymark の Google 連携

## 開発用プロジェクトの準備

1. Supabase に開発用プロジェクトを作り、`supabase/migrations/` の変更を適用します。 [Supabase のマイグレーション手順](https://supabase.com/docs/guides/deployment/database-migrations)
2. [Google Cloud Console](https://console.cloud.google.com/) で開発用プロジェクトを作り、Calendar API と Tasks API を有効化します。OAuth 同意画面を構成し、テストに使う Google アカウントをテストユーザーに登録します。 [同意画面の設定](https://developers.google.com/workspace/guides/configure-oauth-consent)
3. ログイン用と API 連携用の OAuth ウェブクライアントを作ります。ログイン用の承認済みリダイレクト URI は Supabase の Google プロバイダー設定画面に表示される URL です。API 連携用には `https://<project-ref>.supabase.co/functions/v1/google/callback` を登録します。 [Supabase の Google サインイン](https://supabase.com/docs/guides/auth/social-sign-in/auth-google) · [Google のサーバー向け OAuth](https://developers.google.com/identity/protocols/oauth2/web-server)
4. Supabase Auth の Google プロバイダーにログイン用クライアントを設定します。Redirect URLs に、使う環境の URL を追加します。Windows は `http://127.0.0.1:43837/auth/callback`、Android は `dev.daymark.app://auth/callback`、Web は公開先の `/auth/callback` です。 [Supabase のリダイレクト URL](https://supabase.com/docs/guides/auth/redirect-urls)
5. 開発用 Supabase に `google` Edge Function をデプロイします。[既存のセットアップ手順](setup.md) に沿って API 連携用の Client ID、Client Secret、コールバック URL、暗号化鍵を Edge Function の Secrets に設定します。Windows の `daymark.connection.json` に入れるのは Supabase URL と Publishable Key です。

Google Auth Platform の **Data Access** で API 連携に使用するスコープを登録します。 [Google の OAuth 同意画面](https://developers.google.com/workspace/guides/configure-oauth-consent)

- `https://www.googleapis.com/auth/calendar.calendarlist.readonly`
- `https://www.googleapis.com/auth/calendar.events`
- `https://www.googleapis.com/auth/tasks`

Supabase CLI を使う場合は、リポジトリのルートで実行します。`<project-ref>` は開発用プロジェクトの参照 ID に置き換えます。 [Supabase CLI リファレンス](https://supabase.com/docs/reference/cli/introduction)

```text
supabase login
supabase link --project-ref <project-ref>
supabase db push
supabase functions deploy google --project-ref <project-ref>
```

## 通常版の起動

Windows ポータブル版では、`daymark.connection.example.json` を `daymark.connection.json` という名前で `daymark.exe` と同じフォルダーに置き、開発用 Supabase の公開設定を記入して起動します。Android の通常版は [セットアップ手順](setup.md) にある `--dart-define` の公開設定でビルドできます。

Web 版の公開設定は [Web 版の運用手順](web-hosting.md) を参照してください。

1. Google で Daymark にログインします。
2. **設定 → アカウントと同期**で Google Calendar と Google Tasks をそれぞれ連携します。認可画面でもログインに使った Google アカウントを選択します。連携後は最初の同期で保存先を取得します。
3. Daymark でテスト用の予定とタスクをそれぞれ作成して保存します。各項目を開き直し、**Google 同期**からテスト用カレンダーまたはタスクリストを選んで送信します。設定で各サービスの **同期する** を選び、Google 側に 1 件ずつ作成されたことを確認します。
4. 同じテスト用カレンダーとタスクリストに、Google 側でも別の予定とタスクを 1 件ずつ作って同期します。双方で作成した項目を使って、編集と削除が相手側へ伝わることを確認します。

## 同期の範囲

同期対象に選んだ項目は、既存の Daymark ID を保ったまま Google 側と対応づけます。Calendar の新規作成には Daymark ID から決定したイベント ID を使います。Tasks の作成時は、通信が切れた場合に Google 側で照合できるよう、同期用の識別子を Google のタスクのメモに追加します。この識別子は Daymark のメモ表示には現れず、後で Daymark から Google にメモなどを更新すると削除されます。応答を受け取れなかった場合、Tasks に同じ項目を書き直す前に Google 側の結果を確認し、結果が見つかるまで確認中として保持します。 [Calendar のイベント ID](https://developers.google.com/workspace/calendar/api/v3/reference/events) · [Tasks の作成 API](https://developers.google.com/workspace/tasks/reference/rest/v1/tasks/insert)

双方で変更があった項目は **Google 同期**から採用する版を選びます。Daymark で削除した項目は **設定 → アカウントと同期 → 同期競合を確認**から選べます。Google 由来の予定を変更するには、Google 側のカレンダーに書き込み権限が必要です。Tasks には予定日を連携し、時刻付き締切や見積時間は Daymark に保持します。繰り返し項目や既存サブタスクの Google への新規登録、Google Tasks の並べ替え・階層変更の送信は未実装です。

## Classroom と添付 PDF

Classroom API を有効にし、`classroom.courses.readonly` と `classroom.coursework.me.readonly` を API 連携用クライアントに追加します。**設定 → アカウントと同期 → Google Classroom** で授業用の Google アカウントを接続します。受講中のクラスから公開済みの課題、締切、提出状況を取得します。

添付 PDF のプレビューを使う場合は Drive API と `drive.readonly` も有効にし、設定の **Classroom の PDF 閲覧** を同じ授業用アカウントで接続します。

課題名、締切と元のリンクだけを取り込む場合は、タスク画面でテキストまたはカレンダーファイルから読み込めます。ブラウザー拡張を使う場合は [Web 版のホスティング](web-hosting.md#classroom-ブラウザー拡張) を参照してください。
