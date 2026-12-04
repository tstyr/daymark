# Develop a Daymark extension

Start with [the template](examples/plugin-template.json) or the [workspace sample](examples/modular-workspace-plugin.json). Enter your own plugin ID, author, license, version and compatibility range. The [JSON Schema](plugin-manifest.schema.json) can validate field types in an editor. Run the runtime validator to check the same parser and version rules used inside Daymark.

```sh
dart run tool/validate_plugin.dart docs/examples/modular-workspace-plugin.json 0.3.0-alpha.1 web
flutter test test/plugins_test.dart
```

Open More, then Extensions, and paste the JSON. Review the metadata and add it. Select the required permissions, then enable the extension. Check a working contribution and confirm it disappears in safe mode. Changing the manifest version and installing it again resets the permissions. Share a released manifest on GitHub with its license and compatibility notes.

The sample offers a teal accent, a task count on Today, a study-session task, a vocabulary import prompt and an in-app focus notice. [Plugin API 1](plugin-api.md) defines the available contribution values. A searchable GitHub registry and executable extensions are future work.
