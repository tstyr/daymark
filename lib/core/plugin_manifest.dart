import 'dart:convert';

enum PluginCapability {
  theme,
  homeWidget,
  taskTemplate,
  studyPreset,
  focusNotification,
}

const pluginApiVersion = 1;
const pluginManifestLimit = 4096;
const pluginPlatforms = {'android', 'windows', 'web'};
final _identifier = RegExp(r'^[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*){1,4}$');
final _version = RegExp(
  r'^(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})\.(0|[1-9][0-9]{0,3})$',
);

String _text(Object? value, String field, int limit) {
  if (value is! String || value.trim().isEmpty || value.runes.length > limit) {
    throw FormatException('Invalid $field');
  }
  return value;
}

Map<String, dynamic> _object(Object? value, Set<String> fields) {
  if (value is! Map<String, dynamic> ||
      value.keys.any((key) => !fields.contains(key))) {
    throw const FormatException('Unexpected manifest fields');
  }
  return value;
}

String _semver(Object? value, String field) {
  final version = _text(value, field, 14);
  if (!_version.hasMatch(version)) {
    throw FormatException('Invalid $field version');
  }
  return version;
}

int _compare(String a, String b) {
  final first = a.split('.').map(int.parse).toList();
  final second = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    final result = first[i].compareTo(second[i]);
    if (result != 0) return result;
  }
  return 0;
}

Set<String> _strings(Object? value, Set<String> allowed, String field) {
  if (value is! List ||
      value.any((item) => item is! String || !allowed.contains(item)) ||
      value.toSet().length != value.length) {
    throw FormatException('Invalid $field');
  }
  return value.cast<String>().toSet();
}

class PluginContribution {
  const PluginContribution(this.capability, this.title, this.value);
  final PluginCapability capability;
  final String title;
  final String value;
}

class PluginManifest {
  PluginManifest._(this.raw, this.contributions);

  factory PluginManifest.parse(String source) {
    if (source.length > pluginManifestLimit ||
        utf8.encode(source).length > pluginManifestLimit) {
      throw const FormatException('Manifest exceeds 4096 bytes');
    }
    final value = _object(jsonDecode(source), {
      'id',
      'name',
      'description',
      'author',
      'version',
      'api',
      'minDaymark',
      'maxDaymark',
      'platforms',
      'permissions',
      'dependencies',
      'license',
      'contributions',
    });
    final id = _text(value['id'], 'id', 100);
    if (!_identifier.hasMatch(id)) {
      throw const FormatException('Invalid plugin id');
    }
    _text(value['name'], 'name', 80);
    _text(value['description'], 'description', 280);
    _text(value['author'], 'author', 100);
    _text(value['license'], 'license', 80);
    _semver(value['version'], 'plugin');
    if (value['api'] is! int || value['api'] != pluginApiVersion) {
      throw const FormatException('Unsupported plugin API');
    }
    final min = _semver(value['minDaymark'], 'minimum Daymark');
    final max = _semver(value['maxDaymark'], 'maximum Daymark');
    if (_compare(min, max) >= 0) {
      throw const FormatException('Invalid Daymark range');
    }
    if (_strings(value['platforms'], pluginPlatforms, 'platforms').isEmpty) {
      throw const FormatException('Declare a platform');
    }
    final capabilities = PluginCapability.values
        .map((item) => item.name)
        .toSet();
    final permissions = _strings(
      value['permissions'],
      capabilities,
      'permissions',
    );
    final dependencies = value['dependencies'];
    if (dependencies is! Map<String, dynamic> ||
        dependencies.length > 4 ||
        dependencies.keys.any(
          (key) => key == id || key.length > 100 || !_identifier.hasMatch(key),
        )) {
      throw const FormatException('Invalid dependencies');
    }
    for (final version in dependencies.values) {
      _semver(version, 'dependency');
    }
    final entries = value['contributions'];
    if (entries is! List || entries.isEmpty || entries.length > 8) {
      throw const FormatException('Declare 1–8 contributions');
    }
    final contributions = entries.map((raw) {
      final entry = _object(raw, {'type', 'title', 'value'});
      final type = entry['type'];
      if (!permissions.contains(type)) {
        throw const FormatException('Contribution needs its own permission');
      }
      final capability = PluginCapability.values.byName(type as String);
      final contributionTitle = _text(entry['title'], 'title', 80);
      final content = _text(
        entry['value'],
        'value',
        maxValueLength(capability),
      );
      if (capability == PluginCapability.theme &&
          !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(content)) {
        throw const FormatException('Theme colors must be in #RRGGBB format');
      }
      if (capability == PluginCapability.homeWidget &&
          content != 'openTaskCount') {
        throw const FormatException('Unsupported home widget');
      }
      return PluginContribution(capability, contributionTitle, content);
    }).toList();
    return PluginManifest._(
      Map.unmodifiable(value),
      List.unmodifiable(contributions),
    );
  }

  final Map<String, dynamic> raw;
  final List<PluginContribution> contributions;
  String get id => raw['id'] as String;
  String get name => raw['name'] as String;
  String get version => raw['version'] as String;
  Set<String> get permissions =>
      (raw['permissions'] as List).cast<String>().toSet();
  Map<String, dynamic> get dependencies =>
      raw['dependencies'] as Map<String, dynamic>;

  bool compatible(String daymark, String platform) {
    final version = daymark.split('-').first;
    return _version.hasMatch(version) &&
        (raw['platforms'] as List).contains(platform) &&
        _compare(version, raw['minDaymark'] as String) >= 0 &&
        _compare(version, raw['maxDaymark'] as String) < 0;
  }

  static int maxValueLength(PluginCapability capability) =>
      switch (capability) {
        PluginCapability.theme => 7,
        PluginCapability.homeWidget => 24,
        PluginCapability.taskTemplate => 220,
        PluginCapability.studyPreset => 1200,
        PluginCapability.focusNotification => 160,
      };
}
