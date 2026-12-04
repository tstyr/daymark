# Daymark

Daymark brings tasks, a calendar, notes, focus timers and spaced-repetition study into one open-source workspace for Web, Windows and Android.

[Try the Web demo](https://daymark.hakaa.dev/demo/) · [Download Public Alpha](https://github.com/tstyr/daymark/releases/tag/v0.2.1-alpha.1) · [日本語](README.ja.md)

![The Today view with sample tasks and appointments](docs/screenshots/today.png)

[Study on a phone-sized screen](docs/screenshots/workspace-study-mobile.png)

The demo uses sample data and needs neither a Google account nor a backend. The [hosted workspace for registered testers](https://daymark.hakaa.dev/) runs the same Alpha version. Calendar and Tasks sync are paused on the hosted service.

The Modular Workspace development branch includes configurable features, installable Web builds, expanded study imports and a declarative extension API. See [Android](docs/android.md), [offline use](docs/offline.md), and [extension development](docs/plugin-development.md) for the candidate's behavior.

## What you can do

- Plan work with tasks, projects, events, habits and deadlines.
- Record focus sessions, keep notes and see activity in the workspace.
- Create flashcards and quizzes, review on a schedule and plan for exams.
- Sign in with Google to a configured server. Calendar and Tasks are optional connections with separate permission and can be paused by the server operator.

| Platform | Availability |
| --- | --- |
| Web | Run the browser demo on desktop or mobile. |
| Windows | Download the x64 portable demo ZIP or the optional MSI for Windows 10 or 11. Both are unsigned. |
| Android | Download the signed APK for ARM64 phones and tablets running Android 8.0 or later. |

## AI-assisted study imports

Generate a prompt in Study and use it with an AI service of your choice. You can give that service a worksheet image or PDF you have permission to use and ask it for Daymark Study JSON. Paste the output or import JSON, CSV or TSV, then review the cards before adding them. Daymark does not analyze images or send materials to an AI provider. [Import formats and examples](docs/study-import.md)

## Install

**Android**

1. Download `Daymark-0.2.1-alpha.1-Android-arm64.apk` and `SHA256SUMS-Android.txt` from [GitHub Releases](https://github.com/tstyr/daymark/releases/tag/v0.2.1-alpha.1). Compare the APK's SHA-256 hash with the manifest before opening it.
2. Open the APK from your browser or file manager. If Android prompts you, allow installations from that source and confirm. You can turn this permission off again afterward.
3. For updates, open the new APK over the installed copy. Daymark releases use the package ID `dev.daymark.daymark` and the same signing key. A prior development build signed with another key cannot be updated in place. Export any data you need before removing such a build.

The Android Alpha opens at Google sign-in. The hosted workspace is limited to registered testers. The [Web demo](https://daymark.hakaa.dev/demo/) is available without an account.

**Windows**

Extract the x64 portable demo ZIP on Windows 10 or 11 and open `daymark.exe` alongside its DLLs and data directory. You can also use the demo MSI, which was tested in Windows Sandbox. The executable and MSI are unsigned, so Windows may display a warning. See the [installation notes](docs/install-alpha.md) for checksum commands.

## Run from source

For an account-free development build, install Flutter 3.44.9 and Chrome and run the following.

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome --target lib/main_demo.dart
```

The [setup guide](docs/setup.md) covers Windows, Android and a configured workspace.

## Data and privacy

The Public Alpha is free of charge, with no advertising, paid plans or analytics. The workspace export includes active records and study history in JSON. Study decks can also be exported separately. CSV export is a summary and full restore is unavailable. See the [software privacy description](PRIVACY.md).

## Self-hosting and contributing

Use the [self-hosting guide](docs/web-hosting.md) to configure your own server and [Google integration](docs/google-integration.md) when you need it. The browser demo is also buildable as a separate static app.

[Contribute](CONTRIBUTING.md) · [Roadmap](ROADMAP.md) · [Report a security issue](SECURITY.md)

Daymark is available under the [MIT License](LICENSE). Bundled dependencies and assets keep their [upstream licenses](docs/assets.md).
