import 'dart:convert';
import 'dart:io';

import 'package:daymark/core/modules.dart';
import 'package:daymark/core/plugin_manifest.dart';
import 'package:daymark/core/plugins.dart';
import 'package:daymark/core/record.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sample = File(
    'docs/examples/modular-workspace-plugin.json',
  ).readAsStringSync();
  const start = Record(preferencesId, Kind.preference, {});
  PluginCatalog catalog(Record prefs, {String version = '0.3.0-alpha.1'}) =>
      PluginCatalog(prefs, platform: 'web', version: version);
  final sampleId = PluginManifest.parse(sample).id;

  test('checks the version, declarations and unexpected executable fields', () {
    final manifest = PluginManifest.parse(sample);
    expect(manifest.compatible('0.3.0-alpha.1', 'android'), isTrue);
    expect(manifest.compatible('0.2.1', 'web'), isFalse);
    expect(manifest.compatible('0.4.0', 'web'), isFalse);
    expect(manifest.compatible('0.3.0', 'linux'), isFalse);
    for (final changed in [
      {'execution': 'example'},
      {
        'permissions': ['filesystem'],
      },
      {
        'permissions': ['theme'],
      },
      {'api': 2},
      {
        'dependencies': {sampleId: '1.0.0'},
      },
    ]) {
      expect(
        () => PluginManifest.parse(jsonEncode({...manifest.raw, ...changed})),
        throwsFormatException,
      );
    }
    expect(() => PluginManifest.parse(' ' * 4097), throwsFormatException);
  });

  test(
    'denies by default, restores safe mode and clears grants on replacement',
    () {
      final sample = PluginManifest.parse(
        File('docs/examples/modular-workspace-plugin.json').readAsStringSync(),
      );
      final installed = catalog(start).install(sample);
      expect(
        catalog(installed).contributions(PluginCapability.taskTemplate),
        isEmpty,
      );
      final denied = catalog(
        installed,
      ).configure(sampleId, enabled: true, grants: {'theme'});
      expect(catalog(denied).contributions(PluginCapability.theme), isEmpty);
      final allowed = catalog(
        denied,
      ).configure(sampleId, enabled: true, grants: sample.permissions);
      expect(
        catalog(allowed).contributions(PluginCapability.taskTemplate),
        hasLength(1),
      );
      expect(
        catalog(
          allowed.change({'pluginSafeMode': true}),
        ).contributions(PluginCapability.theme),
        isEmpty,
      );
      expect(
        catalog(
          ModulePreferences(allowed).setEnabled(ModuleId.extensions, false),
        ).contributions(PluginCapability.theme),
        isEmpty,
      );
      expect(
        catalog(
          catalog(allowed).install(sample),
        ).contributions(PluginCapability.theme),
        isEmpty,
      );
      expect(catalog(catalog(allowed).uninstall(sampleId)).installed, isEmpty);
    },
  );

  test('stops cyclic dependencies and deduplicates local focus events', () {
    final manifest = PluginManifest.parse(sample);
    final installed = catalog(start).install(manifest);
    final allowed = catalog(
      installed,
    ).configure(sampleId, enabled: true, grants: manifest.permissions);
    final events = PluginFocusEvents();
    final now = DateTime.utc(2026, 12, 5);
    expect(events.start('focus-a', catalog(allowed), now), hasLength(1));
    expect(
      events.start(
        'focus-a',
        catalog(allowed),
        now.add(const Duration(minutes: 1)),
      ),
      isEmpty,
    );
    expect(events.start('focus-b', catalog(allowed), now), isEmpty);
    final first = PluginManifest.parse(
      jsonEncode({
        ...manifest.raw,
        'id': 'example.one',
        'dependencies': {'example.two': '1.0.0'},
      }),
    );
    final second = PluginManifest.parse(
      jsonEncode({
        ...manifest.raw,
        'id': 'example.two',
        'dependencies': {'example.one': '1.0.0'},
      }),
    );
    var prefs = catalog(start).install(first);
    prefs = catalog(prefs).install(second);
    prefs = catalog(
      prefs,
    ).configure(first.id, enabled: true, grants: first.permissions);
    prefs = catalog(
      prefs,
    ).configure(second.id, enabled: true, grants: second.permissions);
    expect(catalog(prefs).issue(first.id), contains('cycle'));
    expect(
      catalog(prefs).contributions(PluginCapability.focusNotification),
      isEmpty,
    );
  });
}
