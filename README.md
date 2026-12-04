# Daymark

Daymark is a free, ad-free, open-source workspace for tasks, calendars, focus, notes and spaced-repetition study. On Web, Windows and Android, choose **Start without an account** to save and work offline on your device.

[Try the Web demo](https://daymark.hakaa.dev/demo/) · [Download Public Alpha](https://github.com/tstyr/daymark/releases/tag/v0.3.1-alpha.1) · [日本語](README.ja.md)

![The Today view with sample tasks and appointments](docs/screenshots/today.png)

[Study on a phone-sized screen](docs/screenshots/workspace-study-mobile.png)

The demo uses temporary sample data. [Local Workspace](docs/local-workspace.md) starts empty and keeps your data on the device or in the browser profile. The optional [hosted cloud workspace](https://daymark.hakaa.dev/) is limited to registered testers. Calendar and Tasks sync are paused on the hosted service.

Modular Workspace includes configurable features, installable Web builds, expanded study imports and a declarative extension API. See [Android](docs/android.md), [offline use](docs/offline.md), and [extension development](docs/plugin-development.md) for the release features.

## What you can do

- Plan work with tasks, projects, events, habits and deadlines.
- Record focus sessions, keep notes and see activity in the workspace.
- Create flashcards and quizzes, review on a schedule and plan for exams.
- Sign in with Google to a configured server. Calendar and Tasks are optional connections with separate permission and can be paused by the server operator.

| Platform | Availability |
| --- | --- |
| Web | Serve the Web/PWA ZIP over HTTPS or try the hosted demo. The installed PWA can open offline after its first online visit. |
| Windows | Download the x64 portable ZIP or the optional MSI for Windows 10 or 11. Both are unsigned. |
| Android | Download the signed APK for ARM64 phones and tablets running Android 8.0 or later. |

## AI-assisted study imports

Generate a prompt in Study and use it with an AI service of your choice. You can give that service a worksheet image or PDF you have permission to use and ask it for Daymark Study JSON. Paste the output or import JSON, CSV or TSV, then review the cards before adding them. Daymark does not analyze images or send materials to an AI provider. [Import formats and examples](docs/study-import.md)

## Install

**Android**

1. Download `Daymark-0.3.1-alpha.1-Android-arm64.apk` and `SHA256SUMS.txt` from [GitHub Releases](https://github.com/tstyr/daymark/releases/tag/v0.3.1-alpha.1). Compare the APK's SHA-256 hash with the manifest before opening it.
2. Open the APK from your browser or file manager. If Android prompts you, allow installations from that source and confirm. You can turn this permission off again afterward.
3. For updates, open the new APK over the installed copy. Daymark releases use the package ID `dev.daymark.daymark` and the same signing key. A prior development build signed with another key cannot be updated in place. Export any data you need before removing such a build.

Open the installed app and choose **Start without an account**.

**Windows**

Extract the x64 portable ZIP on Windows 10 or 11 and open `daymark.exe` alongside its DLLs and data directory. You can also use the MSI, which was tested in Windows Sandbox. The executable and MSI are unsigned, so Windows may display a warning. See the [installation notes](docs/install-alpha.md) for checksum commands.

## Run from source

For an account-free development build, install Flutter 3.44.9 and Chrome and run the following.

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome
```

The [setup guide](docs/setup.md) covers Windows, Android and a configured workspace.

## Data and privacy

The Public Alpha is free of charge, with no advertising, paid plans or analytics. The workspace JSON export includes current records and study history. Study decks can also be exported separately. See the [Local Workspace guide](docs/local-workspace.md) for which data can be imported again and the [software privacy description](PRIVACY.md) for storage details.

## Self-hosting and contributing

Use the [self-hosting guide](docs/web-hosting.md) to configure your own server and [Google integration](docs/google-integration.md) when you need it. The browser demo is also buildable as a separate static app.

[Contribute](CONTRIBUTING.md) · [Roadmap](ROADMAP.md) · [Report a security issue](SECURITY.md)

Daymark is available under the [MIT License](LICENSE). Bundled dependencies and assets keep their [upstream licenses](docs/assets.md).
