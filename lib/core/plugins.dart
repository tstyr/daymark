import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'config.dart';
import 'modules.dart';
import 'plugin_manifest.dart';
import 'record.dart';

String get pluginPlatform => kIsWeb ? 'web' : defaultTargetPlatform.name;

class InstalledPlugin {
  const InstalledPlugin(this.manifest, this.enabled, this.grants);
  final PluginManifest manifest;
  final bool enabled;
  final Set<String> grants;
}

class PluginCatalog {
  PluginCatalog(this.preferences, {String? platform, String? version})
    : platform = platform ?? pluginPlatform,
      version = version ?? AppConfig.version {
    final saved = preferences.data['plugins'];
    if (saved is! Map) return;
    for (final entry in saved.entries.take(maxPlugins)) {
      try {
        final item = entry.value;
        if (item is! Map || item['manifest'] is! String) continue;
        final manifest = PluginManifest.parse(item['manifest'] as String);
        if (manifest.id != entry.key) continue;
        final permissions = item['grants'];
        installed[manifest.id] = InstalledPlugin(
          manifest,
          item['enabled'] == true,
          permissions is List
              ? permissions
                    .whereType<String>()
                    .where(manifest.permissions.contains)
                    .toSet()
              : {},
        );
      } on FormatException {
        if (entry.key is String) invalid.add(entry.key as String);
      }
    }
  }

  static const maxPlugins = 4;
  final Record preferences;
  final String platform;
  final String version;
  final installed = <String, InstalledPlugin>{};
  final invalid = <String>[];

  bool get safeMode => preferences.flag('pluginSafeMode');
  bool get loaded =>
      !safeMode && ModulePreferences(preferences).enabled(ModuleId.extensions);

  String? issue(String id, [Set<String> chain = const {}]) {
    if (chain.contains(id)) return 'Dependency cycle';
    final plugin = installed[id];
    if (plugin == null) return 'Dependency not installed';
    if (!plugin.manifest.compatible(version, platform)) {
      return 'Incompatible platform or version';
    }
    if (!plugin.enabled) return 'Disabled';
    if (!plugin.grants.containsAll(plugin.manifest.permissions)) {
      return 'Permission required';
    }
    for (final requirement in plugin.manifest.dependencies.entries) {
      if (installed[requirement.key]?.manifest.version != requirement.value) {
        return 'Missing compatible dependency: ${requirement.key}';
      }
      final error = issue(requirement.key, {...chain, id});
      if (error != null) return '${requirement.key}: $error';
    }
    return null;
  }

  Iterable<(String, PluginContribution)> contributions(
    PluginCapability capability,
  ) sync* {
    if (!loaded) return;
    for (final entry in installed.entries) {
      if (issue(entry.key) != null ||
          !entry.value.grants.contains(capability.name)) {
        continue;
      }
      for (final item in entry.value.manifest.contributions) {
        if (item.capability == capability) yield (entry.key, item);
      }
    }
  }

  String? get theme {
    final selected = preferences.string('pluginTheme');
    return contributions(
      PluginCapability.theme,
    ).where((entry) => entry.$1 == selected).firstOrNull?.$2.value;
  }

  Map<String, dynamic> get _rows {
    final value = preferences.data['plugins'];
    return value is Map ? Map<String, dynamic>.from(value) : {};
  }

  Record install(PluginManifest manifest) {
    if (!manifest.compatible(version, platform)) {
      throw const FormatException('Incompatible platform or Daymark version');
    }
    final rows = _rows;
    if (!rows.containsKey(manifest.id) && rows.length >= maxPlugins) {
      throw const FormatException('At most four plugins may be installed');
    }
    // Installation and replacement always start with no grants.
    rows[manifest.id] = {'manifest': jsonEncode(manifest.raw)};
    return preferences.change({'plugins': rows});
  }

  Record configure(
    String id, {
    required bool enabled,
    required Set<String> grants,
  }) {
    final plugin = installed[id];
    if (plugin == null) return preferences;
    return preferences.change({
      'plugins': {
        ..._rows,
        id: {
          'manifest': jsonEncode(plugin.manifest.raw),
          'enabled': enabled,
          'grants': grants.where(plugin.manifest.permissions.contains).toList(),
        },
      },
    });
  }

  Record uninstall(String id) {
    final rows = _rows..remove(id);
    return preferences.change({
      'plugins': rows,
      if (preferences.string('pluginTheme') == id) 'pluginTheme': '',
    });
  }
}

class PluginFocusEvents {
  final _seen = <String>{};
  DateTime? _lastNotice;

  List<String> start(String sessionId, PluginCatalog catalog, DateTime now) {
    if (sessionId.isEmpty || _seen.contains(sessionId)) return const [];
    _seen.add(sessionId);
    if (_seen.length > 64) _seen.remove(_seen.first);
    if (_lastNotice != null &&
        now.difference(_lastNotice!) < const Duration(seconds: 20)) {
      return const [];
    }
    final notices = catalog
        .contributions(PluginCapability.focusNotification)
        .map((entry) => entry.$2.value)
        .take(1)
        .toList();
    if (notices.isNotEmpty) _lastNotice = now;
    return notices;
  }
}
