# Daymark の設計

Dart の表示名は `AppConfig`、ネイティブ版の表示名は Android と Windows のリソースで管理する。パッケージ ID と OAuth コールバックの識別子は互換性のため別に管理する。

## 技術構成

Flutter 3.44.9 と Dart 3.12.2、Riverpod、Supabase Auth・PostgreSQL・Realtime、Supabase Edge Functions を使用する。Android は Kotlin、Windows は Flutter の Win32 ランナーを使う。Flutter とプラグインの公開された対応プラットフォームを確認した。実際の検証結果は `verification.md` を参照。

- [Flutter SDK アーカイブ](https://docs.flutter.dev/install/archive) · [Windows](https://docs.flutter.dev/platform-integration/windows/setup) · [Android](https://docs.flutter.dev/platform-integration/android/setup)
- [Riverpod](https://pub.dev/packages/flutter_riverpod) · [Supabase Flutter](https://pub.dev/packages/supabase_flutter) · [Secure Storage](https://pub.dev/packages/flutter_secure_storage)
- [Google ログイン](https://supabase.com/docs/guides/auth/social-sign-in/auth-google) · [RLS](https://supabase.com/docs/guides/database/postgres/row-level-security) · [Realtime](https://supabase.com/docs/guides/realtime/postgres-changes)
- [Google API 用サーバー認可](https://developers.google.com/identity/protocols/oauth2/web-server) · [Calendar 差分同期](https://developers.google.com/workspace/calendar/api/guides/sync) · [Tasks 一覧 API](https://developers.google.com/workspace/tasks/reference/rest/v1/tasks/list)

## 画面

Windows はサイドバー、コンテンツ、当日の予定と集中状態を表示する右ペインを使う。横幅に合わせて右ペインとサイドバーを折りたたむ。Android は下部ナビゲーション、縮小ヘッダー、編集シートを使う。日本語・英語、ライト・ダーク・システム連動、共有の色・角丸・余白を使う。

## 認証と保存

- Google ログインは Supabase Auth の PKCE を使う。Web は同じオリジンの `/auth/callback`、Android は専用 URI、Windows は IPv4 ループバックで認可コードを受け取る。クライアントに設定するのは Supabase の公開キー。
- Supabase セッションと未送信変更は OS のセキュアストレージで分離保存する。アカウントごとにキャッシュのキーを分ける。保存するセッションから Google 用トークンを除く。
- PostgreSQL の所有者は JWT の `auth.uid()` で決定する。端末は SELECT と専用 RPC でアクセスする。RLS と複合キーでユーザーを分離し、クライアントへの管理者権限を付与しない。
- Google API への権限はログインから分離する。追加承認には短命の一回限りの state と PKCE を使う。サーバー側の非公開スキーマで AES-GCM 暗号化した連携資格情報を保管する。暗号鍵は Edge Function の環境変数に置く。
- 通常のエントリーポイントで Local・Cloud・Demo を選択する。Local は SQLite または IndexedDB に保存し、認証と同期を起動しない。デモ専用エントリーポイントは架空データをメモリに保持する。[ローカル保存の設計](local-storage-architecture.md)

## モジュールと拡張機能

Core、Planning、Habits、Focus、Notes、Study、Statistics、Integrations、Extensionsを共通のモジュールIDで管理する。ページと検索はモジュールの有効状態を参照し、ホームの表示順は既存の設定レコードに保持する。ワークスペース同期は無効なモジュールの定期取得を省く。未送信の編集は保持して送信し、明示的な書き出しは無効な種類も取得する。無効化時はFocusのタイマー購読や外部連携呼び出しを停止する。画面を再度有効にすると、保存済みレコードを使用する。

ローカルキャッシュはワークスペースの保存インターフェースを介して読み書きする。既存キーと既存キャッシュ形式を読み込めるようにし、競合の保存を追加した。PWAは静的なアプリ資産をキャッシュし、アカウントデータやOAuthは個別の認証フローで扱う。 [オフラインと更新](offline.md)

拡張機能はバージョン付きのJSONマニフェストと、Daymarkが実装した機能だけを使う。候補版とプラットフォームに合う拡張を、権限、依存関係、セーフモードの条件で絞る。プラグイン自体に認証や実行環境を公開しない。 [Plugin API](plugin-api.md)

## データモデルと同期

タスク、予定、プロジェクト、習慣、締切、ノート、設定などを種類付きの UUID レコードで保存する。バージョンとソフト削除を共通化し、バージョン付き変更 RPC に UUID 操作 ID を渡す。競合時は端末の変更内容を保持し、再適用またはサーバー版の採用を選べる。サーバーは以前のノート版を記録する。予定日と UTC の締切を別フィールドで扱う。

画面は Realtime を再取得の合図として使い、アプリ復帰と通信復旧でも再取得する。バックオフを行い、ローカルの未送信変更を同期中として表示する。通常の削除はソフト削除として配信する。

公式環境は Realtime の代わりにポーリングを使う。種類ごとの更新時刻とレコード ID でページをたどり、短い重複期間を設けて並行更新を再取得する。マイグレーション 010 で索引、サーバー時刻 RPC、ユーザー単位のワークスペース容量制限を追加する。将来のモジュールと拡張機能の境界は [ロードマップ](../ROADMAP.md) に記載する。

クラウドのタイマーはサーバー時刻に基づく状態遷移 RPC を使う。ユーザー単位で 1 件をロックし、完了した区間はセッション ID と区間番号で重複を防ぐ。ローカルでは端末時刻に基づく状態と区間を同じトランザクションで更新する。どちらも秒ごとの書き込みを行わない。

## プラットフォームと同期の制約

Google Tasks は予定日までを同期し、時刻付き締切は Daymark に保存する。作成の応答を受け取れなかった場合は、再試行の前に Google 側で対象のタスクを照合する。Android のバックグラウンド動作と通知は端末の権限と電力設定に従う。

## 暗記

単語帳、カード本文、習得状態、評価履歴、セッション、試験計画をそれぞれ独立した `workspace_records` の種類で保存する。既存の RLS、オフラインキュー、操作 ID とバージョン検査を共用し、新しい API に公開鍵以外の認証情報を持たせない。

評価履歴は追記のみで、同じセッションの同じ出題への評価は決定論的な ID を持つ。複数端末の評価を時系列で再計算し、習得状態は同期時に再構築できる。取得済みの評価履歴は端末に保持し、次回は最近の変更を重ねて取得する。カードと履歴はページ分割して読み出す。

暗記の予定は Daymark のカレンダーに集約して表示する。試験対策の再計算は既存の予定やタスクを書き換えない。書き出しと取り込みには [Daymark Study v1](study-import.md) を使う。
