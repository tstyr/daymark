# Web app and offline work

The release packager installs the Web manifest and generates a revisioned worker from the final Flutter build. For a self-hosted build, use `flutter build web --release --no-web-resources-cdn --pwa-strategy=none`, then run `python scripts/configure_pwa.py build/web`. Apply the Flutter base path for subdirectory hosting and serve the entire build on HTTPS. Add `--demo` after building the separate demo entry point.

Chrome can offer installation from Daymark or the browser menu. In Safari on iPad, use Share, then Add to Home Screen. The installed app uses standalone display. Visit once online and allow the static cache to finish before opening offline.

The worker hashes and caches only the packaged shell, fonts and assets. OAuth redirects, account APIs and requests with authorization headers go to the network. An update waits until all Daymark tabs close, so an active editor can finish saving. The new worker removes only older static caches for its own scope. Serve `service-worker.js` with revalidation and switch the static release atomically.

The signed-in workspace persists account-scoped records, unconfirmed operation IDs and conflicts in the existing secure workspace cache. Task, note and study edits use the same existing queue. The Web client retries when the browser reconnects; the normal poll and the manual retry remain available. If another device changes a record first, review the versions before choosing what to keep. A storage error means a change may be available only as long as the current session stays open. Keep a copy of important unsent work before clearing browser data.

The demo opens without an account and resets its sample workspace when reloaded. For an authenticated offline restart, sign in online first and use a build with embedded public endpoint settings. A fresh sign-in or an expired session may require connectivity. Timer history and cross-device state still depend on server reconciliation. There is no persistent account-free workspace in this release.
