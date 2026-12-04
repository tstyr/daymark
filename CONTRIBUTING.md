# Contributing

Start with the [local setup guide](docs/setup.md). Run the sample workspace with Flutter 3.44.9.

```sh
flutter pub get --enforce-lockfile
flutter run -d chrome --target lib/main_demo.dart
```

Flutter contributors can work in lib and test. Kotlin contributors can use the Android runner, and Windows contributors can work on the Win32 runner and packaging. UI, translation and device testing contributions are welcome. Japanese and English UI strings live beside their screens. Swift and extension proposals belong in a roadmap discussion until those targets exist.

- Run Dart format, Flutter analyze and Flutter test for Dart changes.
- Run Deno format, check and tests for the Google service.
- Add migration and regression coverage for schema changes and run Supabase DB tests.
- Use synthetic data when attaching screenshots or logs. Describe the behavior, environment and result in a pull request.
- Keep credentials, debug symbols, connection files and exports out of commits. Use the redacted scan in [SECURITY.md](SECURITY.md).

Please read the [code of conduct](CODE_OF_CONDUCT.md). The [support guide](SUPPORT.md) points to the relevant issue templates.
