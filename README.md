# Daymark

Daymark brings tasks, a calendar, notes, focus timers and spaced-repetition study into one open-source workspace for Web, Windows and Android.

[Try the Web demo](https://daymark.hakaa.dev/demo/) · [Download Public Alpha](https://github.com/tstyr/daymark/releases/tag/v0.2.1-alpha.1) · [日本語](README.ja.md)

![The Today view with sample tasks and appointments](docs/screenshots/today.png)

The demo uses sample data and needs neither a Google account nor a backend. The [hosted workspace for registered testers](https://daymark.hakaa.dev/) runs the same Alpha version. Calendar and Tasks sync are paused on the hosted service.

## What you can do

- Plan work with tasks, projects, events, habits and deadlines.
- Record focus sessions, keep notes and see activity in the workspace.
- Create flashcards and quizzes, review on a schedule and plan for exams.
- Sign in with Google to a configured server. Calendar and Tasks are optional connections with separate permission and can be paused by the server operator.

| Platform | Availability |
| --- | --- |
| Web | Run the browser demo on desktop or mobile. |
| Windows | Download the unsigned x64 portable demo for Windows 10 or 11. |
| Android | Build from source for ARM64 on Android 8.0 or newer. Signed distribution is pending. |

## AI-assisted study imports

Generate a prompt in Study and use it with an AI service of your choice. You can give that service a worksheet image or PDF you have permission to use and ask it for Daymark Study JSON. Paste the output or import JSON, CSV or TSV, then review the cards before adding them. Daymark does not analyze images or send materials to an AI provider. [Import formats and examples](docs/study-import.md)

## Install or run from source

For an account-free development build, install Flutter 3.44.9 and Chrome and run the following.

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome --target lib/main_demo.dart
```

For the Windows portable demo, extract the ZIP and open `daymark.exe` alongside its DLLs and data directory. The [installation notes](docs/install-alpha.md) cover checksums and signing. The [setup guide](docs/setup.md) covers Windows, Android and a configured workspace.

## Data and privacy

Daymark has no advertising or analytics. The workspace export includes active records and study history in JSON. Study decks can also be exported separately. CSV export is a summary and full restore is unavailable. See the [software privacy description](PRIVACY.md).

## Self-hosting and contributing

Use the [self-hosting guide](docs/web-hosting.md) to configure your own server and [Google integration](docs/google-integration.md) when you need it. The browser demo is also buildable as a separate static app.

[Contribute](CONTRIBUTING.md) · [Roadmap](ROADMAP.md) · [Report a security issue](SECURITY.md)

Daymark is available under the [MIT License](LICENSE). Bundled dependencies and assets keep their [upstream licenses](docs/assets.md).
