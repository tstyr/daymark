import 'dart:js_interop';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:web/web.dart' as web;

@JS('daymarkOAuthReturn')
external JSString? get _oauthReturn;

@JS('daymarkOAuthReturn')
external set _oauthReturn(JSString? value);

Uri? takeOAuthReturn() {
  final raw = _oauthReturn?.toDart ?? web.window.location.href;
  _oauthReturn = null;
  final uri = Uri.tryParse(raw);
  if (uri?.path != '/auth/callback') return null;
  web.window.history.replaceState(null, '', '/');
  return uri;
}

GotrueAsyncStorage browserPkceStorage(GotrueAsyncStorage fallback) =>
    _BrowserPkceStorage(fallback);

void openWebAuth(Uri uri) => web.window.location.assign(uri.toString());

class _BrowserPkceStorage extends GotrueAsyncStorage {
  _BrowserPkceStorage(this.fallback);

  static const _backupLifetime = Duration(minutes: 5);
  final GotrueAsyncStorage fallback;
  String? _usedVerifier;

  String _storageKey(String key) => 'daymark.browser.pkce.$key';

  Future<String?> _readBackup(String key) async {
    try {
      final backup = await fallback.getItem(key: key);
      if (backup == null) return null;
      final separator = backup.indexOf(':');
      if (separator < 0) return null;
      final expiresAt = int.tryParse(backup.substring(0, separator));
      if (expiresAt == null ||
          expiresAt <= DateTime.now().millisecondsSinceEpoch) {
        return null;
      }
      return backup.substring(separator + 1);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> getItem({required String key}) async {
    String? inTab;
    try {
      inTab = web.window.sessionStorage.getItem(_storageKey(key));
    } catch (_) {
      // Some browser contexts block access to session storage.
    }
    return _usedVerifier = inTab ?? await _readBackup(key);
  }

  @override
  Future<void> setItem({required String key, required String value}) async {
    var savedInTab = false;
    try {
      web.window.sessionStorage.setItem(_storageKey(key), value);
      savedInTab = true;
    } catch (_) {
      // The encrypted backup can also be used in this tab.
    }
    final expiresAt = DateTime.now()
        .add(_backupLifetime)
        .millisecondsSinceEpoch;
    try {
      // A callback can land in a second tab of the same browser.
      await fallback.setItem(key: key, value: '$expiresAt:$value');
    } catch (_) {
      if (!savedInTab) rethrow;
    }
  }

  @override
  Future<void> removeItem({required String key}) async {
    try {
      web.window.sessionStorage.removeItem(_storageKey(key));
    } catch (_) {
      // Storage permissions can differ between the opening and returning pages.
    }
    final usedVerifier = _usedVerifier;
    _usedVerifier = null;
    if (usedVerifier != null && usedVerifier == await _readBackup(key)) {
      try {
        await fallback.removeItem(key: key);
      } catch (_) {
        // A storage failure here must not discard an exchanged session.
      }
    }
  }
}
