# Local Workspace storage

`WorkspaceMode` selects a backend. The shared model and UI use `Record` and `Workspace` for planning, notes, study, configuration and declarative plugins. Local Workspace also implements `WorkspaceStorage`. Cloud keeps its existing Supabase session, API, cache and queue. Demo uses memory. A local workspace never creates a Supabase client.

| Platform | Storage | Upstream |
| --- | --- | --- |
| Windows 10/11 and Android 8+ | SQLite in the per-user application support directory | [sqlite3 3.5.2](https://pub.dev/packages/sqlite3/versions/3.5.2), MIT. SQLite itself is public domain. [path_provider 2.1.6](https://pub.dev/packages/path_provider/versions/2.1.6), BSD-3-Clause. |
| Web/PWA | IndexedDB, scoped to the origin and profile | [Indexed Database API](https://w3c.github.io/IndexedDB/). Daymark optionally requests [persistent storage](https://storage.spec.whatwg.org/#dom-storagemanager-persist). |

The Flutter toolchain locks compatible dependencies. The native SQLite dependency provides binary assets for Windows x64 and Android ARM64. The Web build links the browser adapter and ships no SQLite Wasm. SQLite I/O runs in a background isolate. Large imports commit in one transaction. Each attachment is stored as binary data under its own key so ordinary record edits never read or rewrite the attachment library.

## Atomic writes and upgrades

SQLite opens with WAL and full synchronization. IndexedDB groups operations in a read/write transaction and requests strict durability. Both compare the loaded row version and a workspace deletion marker before committing. Batches either commit together or stay out. Other windows detect changes on refresh. When a save fails, the UI displays a storage error and lets the user copy the unsaved records or retry a write without a version conflict.

The initial database schema is version 1. SQLite creates the table and updates `user_version` inside a transaction. IndexedDB creates its version 1 object store in the browser's upgrade transaction. Future migrations can extend each versioned path. A database created by a newer app fails to open with the older adapter. The service worker manages versioned static files without touching IndexedDB.

The local timer stores its wall-clock anchor and timer state on every command. If a countdown expired with the app closed, the reopened app advances the due interval. The state and its history entry commit together using a comparison against the previous timer state. Concurrent windows cannot advance the same transition twice. If the device clock is changed while the app is closed, elapsed time can change with it.

Deleting local content removes records, timer state, history and attachments in one transaction. The deletion marker keeps previously open windows from recreating old records. The separate launch preferences and any voluntary self-host connection setting contain no user content. Local databases are unencrypted at the application level. The documented protections are sandboxing, browser origin isolation and integrity checks.
