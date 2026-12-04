# Web app and offline work

The release packager installs the Web manifest and generates a revisioned worker from the final Flutter build. For a self-hosted build, use `flutter build web --release --no-web-resources-cdn --pwa-strategy=none`, then run `python scripts/configure_pwa.py build/web`. Apply the Flutter base path for subdirectory hosting and serve the entire build on HTTPS. Add `--demo` after building the separate demo entry point.

Chrome can offer installation from Daymark or the browser menu. In Safari on iPad, use Share, then Add to Home Screen. The installed app uses standalone display. Visit once online and allow the static cache to finish before opening offline.

The worker hashes and caches only the packaged shell, fonts and assets. OAuth redirects, account APIs and requests with authorization headers go to the network. An update waits until all Daymark tabs close, so an active editor can finish saving. The new worker removes only older static caches for its own scope. Serve `service-worker.js` with revalidation and switch the static release atomically.

The signed-in workspace persists account-scoped records, unconfirmed operation IDs and conflicts in the existing secure workspace cache. Task, note and study edits use the same existing queue. The Web client retries when the browser reconnects; the normal poll and the manual retry remain available. If another device changes a record first, review the versions before choosing what to keep. A storage error means a change may be available only as long as the current session stays open. Keep a copy of important unsent work before clearing browser data.

For account-free offline use, select **Start without an account** in the usual app. Local Workspace stores tasks, study data, attachments and timer history in IndexedDB. An update changes the static cache and keeps the IndexedDB database. Settings can request persistent browser storage. Browser eviction, site-data clearing and private browsing can still limit retention. The first Web visit needs a connection for the app files. [Local Workspace](local-workspace.md)

The demo resets its samples on reload. Cloud Workspace needs an online sign-in before offline use. A restored session can read its device cache and queue edits. Timer history and cross-device state depend on server reconciliation.
