# Daymark

Daymark is a self-hosted planner for Web, Windows and Android. It brings a calendar, tasks, focus timers, notes and spaced-repetition study into one workspace.

[日本語](README.ja.md)

![Daymark's Today view with sample tasks and appointments](docs/screenshots/today.png)

## Integrations

- Supabase handles Google sign-in and keeps your workspace in sync across devices.
- Google Calendar and Google Tasks can sync selected records in both directions.

## Study

Create decks or [import cards from an external AI](docs/study-import.md), then study with flashcards, quizzes and exam plans. The [Study guide](docs/study.md) covers importing, daily reviews and how study connects to Daymark tasks and the calendar.

## Run locally

With Flutter 3.44.9 and Chrome installed, run these commands from the repository root.

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome --target lib/main_demo.dart
```

The demo starts with sample data and works without a Google account or backend. Use `-d windows` for the Windows runner or pick an Android device from `flutter devices`.

The regular app starts from `lib/main.dart`. See the [local setup guide](docs/setup.md) for native SDKs, [web hosting](docs/web-hosting.md) for deployment and [Google integration](docs/google-integration.md) for sign-in and sync.

## License

Daymark is available under the [MIT License](LICENSE). Bundled assets and dependencies retain their [upstream licenses](docs/assets.md).

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md)
