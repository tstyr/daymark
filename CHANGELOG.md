# Changelog

## 0.3.1-alpha.1

- Added Local Workspace for account-free use on Windows, Android and Web/PWA.
- Save workspace records, preferences, study attachments and the focus timer in SQLite or IndexedDB.
- Added workspace switching and local storage usage, browser persistence, JSON import and device data deletion.
- Recover local timers on restart and prevent duplicate focus history when two windows advance the same timer.

## 0.3.0-alpha.1

- Added feature controls, ordered navigation and more options for Today.
- Added Android bottom-bar pins, responsive layouts, AMOLED and device colors, a focus shortcut and tile, and incoming study files.
- Added installable, revisioned Web builds and restored queued changes and sync conflicts after an offline restart.
- Added timed and alternating study sessions, local card attachments, multi-file imports, review-preserving updates, and previews for combined plan imports.
- Added declarative plugins with explicit grants, safe mode, version validation and developer examples.

## 0.2.1-alpha.1

- Added separate official and demo release candidate builds for Web, Windows and Android.
- Added on-device JSON export of the workspace, including study history, and file saving for exports.
- Prevented sync from recreating the device cache after account deletion.
- Added independent Calendar and Tasks controls, indexed incremental workspace polling and configurable per-account storage quotas.
- Added release packaging, repository support templates and hosted operations and service policy drafts.

## 0.2.0

- Added study decks, AI-assisted imports, flashcards, quizzes, spaced reviews and exam plans.
- Removed Google Classroom and its attachment and browser integrations. The migration keeps imported assignments as regular tasks.

## 0.1.11

- Fixed Web sign-in on iPad when Google returns to Daymark with an empty URL fragment.

## 0.1.10

- Open Google sign-in in the current tab and finish sign-in if the callback returns in another tab in the same browser.

## 0.1.5–0.1.9

- Import Google Classroom assignments and display deadlines and submission status in Daymark.
- Support a separate Google account for Classroom and preview attached Drive PDFs after authorization.
- Import assignments from pasted text, calendar files or the optional Classroom browser extension.

## 0.1.4

- Preserve the Google login return before Flutter starts, and finish the exchange in the tab that initiated it.

## 0.1.3

- Added deployment files for running Supabase Auth, PostgREST, and the existing Google integration against a private PostgreSQL cluster on Linux.
- The web connection settings now support polling on installations without a Realtime service and show Google sign-in when the server is configured.

## 0.1.2

- Added a browser build of the Daymark workspace and an isolated demo at `/demo/`.
- Added same-origin Google sign-in callbacks and a return to the web app after connecting Calendar or Tasks.
- Added a public runtime connection file and a deployable Nginx configuration.

## 0.1.1

- Added per-item export destinations, safe retry and local or Google conflict resolution for Calendar and Tasks.
- Added account matching for optional Google grants and public runtime connection settings for the Windows build.

## 0.1.0

- Added a native Flutter workspace with an isolated synthetic demo.
- Added tasks, projects, calendar views, habits, deadlines, Markdown notes, focus modes and activity history.
- Added versioned Supabase synchronization, account-scoped RLS, timer commands and optional Google API authorization.
- See the [verification report](docs/verification.md) for local test coverage and remaining features.
