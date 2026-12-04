# Daymark v0.2.1-alpha.1

## 日本語

Daymark は、予定・タスク・集中タイマー・暗記をひとつのワークスペースにまとめた、MIT ライセンスの Public Alpha です。

- [Web デモ](https://daymark.hakaa.dev/demo/) を開くと、アカウントなしでサンプルの予定、タスク、単語帳を試せます。
- Windows x64 はポータブルデモ ZIP を展開し、DLL と data フォルダーのそばにある daymark.exe を起動します。実行ファイルは未署名のため Windows の警告が出る場合があります。
- Web デモ ZIP は HTTPS の静的ホストのルートに展開できます。添付ファイルは SHA256SUMS.txt と照合してください。
- AI インポートでは、利用許可のある問題集の画像や PDF を任意の AI サービスへ渡し、生成された Daymark Study JSON を取り込めます。Daymark 自体は画像解析や AI への自動送信を行いません。
- デモは架空のデータを端末上で使用します。公式ワークスペースの新規登録はテストアカウントに限定しています。Calendar・Tasks の連携は停止中です。
- Android の署名済み APK と Windows MSI は今回の添付対象外です。データのエクスポート範囲や既知の制限は公開準備報告に記載しています。

[公開準備報告](https://github.com/tstyr/daymark/blob/main/docs/public-release-readiness.md) · [不具合報告](https://github.com/tstyr/daymark/issues) · [セキュリティ報告](https://github.com/tstyr/daymark/security/policy) · [ロードマップ](https://github.com/tstyr/daymark/blob/main/ROADMAP.md)

## English

Daymark is an MIT-licensed Public Alpha for calendars, tasks, focus sessions and spaced-repetition study.

- Open the [Web demo](https://daymark.hakaa.dev/demo/) to try sample events, tasks and decks without an account.
- On Windows x64, extract the portable demo and run daymark.exe beside its DLLs and data directory. Windows may show a warning because the executable is unsigned.
- Extract the Web demo archive at the root of an HTTPS static host. Verify attached files against SHA256SUMS.txt.
- To import study material, give a worksheet image or PDF you have permission to use to an AI service of your choice and ask it for Daymark Study JSON. Import that output into Daymark. The app does not analyze images or submit material to an AI service.
- The demo uses fictional data on the device. The hosted workspace currently accepts only test accounts, and Calendar and Tasks sync are paused.
- A signed Android APK and a Windows MSI are outside this release's attachments. The release-readiness report lists export coverage and known limits.

[Release readiness](https://github.com/tstyr/daymark/blob/main/docs/public-release-readiness.md) · [Report a bug](https://github.com/tstyr/daymark/issues) · [Security](https://github.com/tstyr/daymark/security/policy) · [Roadmap](https://github.com/tstyr/daymark/blob/main/ROADMAP.md)
