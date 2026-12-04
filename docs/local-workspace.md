# Local Workspace

Choose **Start without an account** on the first screen. The app opens an empty workspace and remembers the choice the next time it starts. The Windows and Android apps can start offline. A Web browser needs the app files once online before it can open the PWA offline.

| Mode | Account | Saved data |
| --- | --- | --- |
| Local | None | On the device, or in the current Web origin and browser profile |
| Cloud | Google login for the selected Supabase server | On that server with a separate on-device sync cache |
| Demo | None | Temporary sample data in memory |

The option to use a self-hosted server needs that server's Supabase URL and publishable key. Its Google provider and callback routes must be configured by the operator. The official cloud currently accepts approved test accounts. Daymark does not upload local data when you switch workspaces. From Settings, use **Switch workspace** to return to the chooser.

## Save, move or delete data

- Use **Settings → Data → Export JSON** to save records, study history and settings. Focus history, the active timer and card attachments are outside this export. CSV gives a list of record titles and dates.
- **Settings → Data → Import JSON** accepts up to 500 records and 2 MB. It can add tasks, events, notes, habits, deadlines and projects. Study decks use their own import and export in Study. An export is useful for moving supported records. Full restore is outside this release.
- **Delete local data** clears the local records, preferences, focus history and attachments for this app or browser profile. Switch the visible workspace before editing a different store.
- On the Web, use **Request persistent storage** where the browser supports it. Clearing site data can still remove everything. Private windows and low storage can shorten retention. Web storage follows the browser profile and origin.
- A card can have one image and one audio file, each limited to 512 KiB. The app stores these files alongside local records and does not upload them.

## 日本語

初回画面で「アカウントなしで始める」を選ぶと、空のローカルワークスペースが開きます。次回は直接開きます。Windows・Android はオフラインで起動でき、Web は初回のアプリ資産取得後にオフラインで開けます。

- 「設定 → ワークスペース」から切り替えられます。ローカルは端末内に保存、クラウドは選択した Supabase サーバーと同期、デモはサンプルを一時表示します。切り替えてもローカルのデータは自動転送されません。
- JSON の書き出しには現在のレコード、学習履歴、設定が入ります。添付ファイルや集中履歴、進行中のタイマーは含まれません。設定の JSON 取り込みではタスク、予定、ノート、習慣、締切、プロジェクトを追加できます。教材は暗記画面から取り込んでください。完全復元には未対応です。
- ブラウザー版では設定から永続ストレージを要求できます。サイトデータの削除、容量不足、プライベートブラウジングでデータが失われる場合があります。
- 設定の「ローカルデータを削除」で、このワークスペースのレコード、設定、添付ファイル、集中履歴を消去できます。
