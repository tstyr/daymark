import 'dart:convert';

import 'platform_connection.dart'
    if (dart.library.io) 'platform_connection_native.dart'
    if (dart.library.js_interop) 'platform_connection_web.dart';

abstract final class AppConfig {
  static const version = '0.3.1-alpha.1';
  static const official =
      String.fromEnvironment('DAYMARK_DISTRIBUTION') == 'official';
  static const repositoryUrl = 'https://github.com/tstyr/daymark';
  static const name = String.fromEnvironment(
    'DAYMARK_NAME',
    defaultValue: 'Daymark',
  );
  static const _builtUrl = String.fromEnvironment('SUPABASE_URL');
  static const _builtKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static String? _localUrl, _localKey;
  static bool _realtimeEnabled = const bool.fromEnvironment(
    'DAYMARK_REALTIME_ENABLED',
    defaultValue: !official,
  );
  static bool _calendarEnabled = const bool.fromEnvironment(
    'DAYMARK_GOOGLE_CALENDAR_ENABLED',
    defaultValue: !official,
  );
  static bool _tasksEnabled = const bool.fromEnvironment(
    'DAYMARK_GOOGLE_TASKS_ENABLED',
    defaultValue: !official,
  );
  static bool _googleLoginEnabled = true;
  static bool get realtimeEnabled => _realtimeEnabled;
  static bool get googleLoginEnabled => _googleLoginEnabled;
  static bool googleSyncEnabled(String service) => switch (service) {
    'calendar' => _calendarEnabled,
    'tasks' => _tasksEnabled,
    _ => false,
  };
  static String get supabaseUrl => _localUrl ?? _builtUrl;
  static String get publishableKey => _localKey ?? _builtKey;
  static const privacyUrl = String.fromEnvironment('DAYMARK_PRIVACY_URL');
  static const termsUrl = String.fromEnvironment('DAYMARK_TERMS_URL');
  static const androidCallback = 'dev.daymark.app://auth/callback';
  static const windowsCallback = 'http://127.0.0.1:43837/auth/callback';

  static bool validSelfHostedConnection(String url, String key) =>
      _isEndpoint(url) && _publicKey(key);

  static bool setSelfHostedConnection(String url, String key) {
    if (!validSelfHostedConnection(url, key)) return false;
    _localUrl = url;
    _localKey = key;
    return true;
  }

  static void resetConnection() {
    _localUrl = null;
    _localKey = null;
    _realtimeEnabled = const bool.fromEnvironment(
      'DAYMARK_REALTIME_ENABLED',
      defaultValue: !official,
    );
    _calendarEnabled = const bool.fromEnvironment(
      'DAYMARK_GOOGLE_CALENDAR_ENABLED',
      defaultValue: !official,
    );
    _tasksEnabled = const bool.fromEnvironment(
      'DAYMARK_GOOGLE_TASKS_ENABLED',
      defaultValue: !official,
    );
    _googleLoginEnabled = true;
  }

  static Future<void> loadConnection() async {
    if (_builtUrl.isNotEmpty || _builtKey.isNotEmpty) {
      return;
    }
    try {
      final value = await readPublicConnection();
      if (value == null || value.length > 8192) return;
      final json = jsonDecode(value);
      if (json case {
        'supabaseUrl': final String url,
        'publishableKey': final String key,
      } when _isEndpoint(url) && _publicKey(key)) {
        _localUrl = url;
        _localKey = key;
        _realtimeEnabled = json['realtime'] != false;
        _googleLoginEnabled = json['googleLoginEnabled'] != false;
        _calendarEnabled =
            _calendarEnabled && json['googleCalendarEnabled'] != false;
        _tasksEnabled = _tasksEnabled && json['googleTasksEnabled'] != false;
      }
    } on FormatException {
      // Invalid local settings leave the sign-in screen unconfigured.
    }
  }

  static bool get configured =>
      _publicKey(publishableKey) && _isEndpoint(supabaseUrl);

  static bool _isEndpoint(String value) {
    if (value.length > 120) return false;
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host)));
  }

  static bool _publicKey(String value) {
    if (RegExp(r'^sb_publishable_[A-Za-z0-9_-]{8,512}$').hasMatch(value)) {
      return true;
    }
    try {
      final parts = value.split('.');
      if (parts.length != 3) return false;
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return payload is Map && payload['role'] == 'anon';
    } catch (_) {
      return false;
    }
  }

  static Uri webCallback(Uri page) => Uri.parse('${page.origin}/auth/callback');
}
