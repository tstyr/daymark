# Local Workspace verification

Run `flutter pub get --enforce-lockfile`, `flutter analyze` and `flutter test` with Flutter 3.44.9. The release pipeline also builds the Windows, Android and Web targets and runs the backend, database and dependency checks.

## Automated coverage

| Scenario | Check |
| --- | --- |
| Account-free start | The normal entry point lists Local, Cloud, Demo and self-hosted connection. Local is the primary action. |
| SQLite restart | A reopened database retains a task, event, note, exam plan, settings, 1,500 imported study cards, a review and separate image/audio data. |
| Migration and interrupted writes | A version 0 database opens as version 1. A transaction closed before commit leaves the previous state. A simulated storage write failure displays an error, then a retry commits the pending edit. |
| Concurrent edits and deletion | An older window's conflicting batch rolls back as a whole. A stale attachment write after deletion fails. Local deletion keeps the selected launch mode. |
| Focus | Two controllers reload the same expired timer. Advancing from both leaves one completed interval. Local deletion removes the timer and its history. |
| Mode separation | Demo records stay in memory. Local records open without a Supabase client. The existing signed-in workspace test still restores account-scoped offline records and conflicts. |

## Distribution checks

Check the signed ARM64 APK over the previous public version. Run the portable ZIP and install, launch and remove the MSI in an isolated Windows environment. Check the official and demo Web ZIPs with the revisioned worker, and test account-free use after switching the browser offline. The release notes record which platform checks ran for the distribution files.

Real-device iPad Home Screen installation, OEM Android widget and Quick Settings behavior, DeX and foldable behavior, persistence across a physical device reboot and production Google OAuth require separate testing. Browser WebKit automation does not replace iPad device testing. The quota test isolates a storage failure and does not predict how a particular browser will evict data.
