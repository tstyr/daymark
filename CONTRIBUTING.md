# Contributing

Start with the [local setup guide](docs/setup.md). Use sample records when sharing screenshots or describing a bug. In a pull request, describe the behavior that changed and how you tested it.

- Flutter changes use `dart format`, `flutter analyze` and `flutter test`. Update `pubspec.lock` when dependencies change.
- Google integration changes use `deno test supabase/functions/google`.
- Database changes need a migration and `supabase test db`.

Use [SECURITY.md](SECURITY.md) for vulnerability reports. To scan staged changes locally, run `gitleaks git --staged --redact --no-banner`.
