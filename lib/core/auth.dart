import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'browser_auth.dart' if (dart.library.js_interop) 'browser_auth_web.dart';
import 'config.dart';

const _secure = FlutterSecureStorage();

class SecureSession extends LocalStorage {
  const SecureSession(this.namespace);
  final String namespace;
  String get _key => 'daymark.session.v1.$namespace';

  @override
  Future<String?> accessToken() => _secure.read(key: _key);
  @override
  Future<bool> hasAccessToken() => _secure.containsKey(key: _key);
  @override
  Future<void> initialize() async {}
  @override
  Future<void> removePersistedSession() => _secure.delete(key: _key);
  @override
  Future<void> persistSession(String persistSessionString) {
    final payload = jsonDecode(persistSessionString) as Map<String, dynamic>
      ..remove('provider_token')
      ..remove('provider_refresh_token');
    return _secure.write(key: _key, value: jsonEncode(payload));
  }
}

class SecurePkce extends GotrueAsyncStorage {
  const SecurePkce();
  @override
  Future<String?> getItem({required String key}) =>
      _secure.read(key: 'daymark.pkce.$key');
  @override
  Future<void> setItem({required String key, required String value}) =>
      _secure.write(key: 'daymark.pkce.$key', value: value);
  @override
  Future<void> removeItem({required String key}) =>
      _secure.delete(key: 'daymark.pkce.$key');
}

bool androidAuthCallback(Uri uri) =>
    uri.scheme == 'dev.daymark.app' &&
    uri.host == 'auth' &&
    uri.path == '/callback' &&
    uri.queryParametersAll['code']?.length == 1 &&
    uri.fragment.isEmpty;

bool webAuthCallback(Uri uri, Uri page) {
  final callback = AppConfig.webCallback(page);
  final codes = uri.queryParametersAll['code'];
  return uri.scheme == callback.scheme &&
      uri.authority == callback.authority &&
      uri.path == callback.path &&
      uri.fragment.isEmpty &&
      codes?.length == 1 &&
      codes!.single.isNotEmpty &&
      codes.single.length <= 512;
}

Future<void> googleSignIn(SupabaseClient client) async {
  if (kIsWeb) {
    final link = await client.auth.getOAuthSignInUrl(
      provider: OAuthProvider.google,
      redirectTo: AppConfig.webCallback(Uri.base).toString(),
      queryParams: {'prompt': 'select_account'},
    );
    openWebAuth(Uri.parse(link.url));
    return;
  }

  if (!Platform.isWindows) {
    final opened = await client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: AppConfig.androidCallback,
      authScreenLaunchMode: LaunchMode.externalApplication,
      queryParams: {'prompt': 'select_account'},
    );
    if (!opened) throw StateError('Browser unavailable');
    return;
  }

  final callback = Uri.parse(AppConfig.windowsCallback);
  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    callback.port,
  );
  final authorized = Completer<String>();
  final listener = server.listen((request) async {
    final valid =
        request.method == 'GET' &&
        request.uri.path == callback.path &&
        request.headers.value(HttpHeaders.hostHeader) == callback.authority;
    final codes = request.uri.queryParametersAll['code'];
    final code = codes?.length == 1 ? codes!.single : null;
    request.response.headers.set('Cache-Control', 'no-store');
    request.response.headers.set('Referrer-Policy', 'no-referrer');
    request.response.statusCode = !valid
        ? HttpStatus.notFound
        : code == null
        ? HttpStatus.badRequest
        : HttpStatus.ok;
    request.response.headers.contentType = ContentType.text;
    request.response.write(
      valid && code != null
          ? 'Return to the app to complete sign-in.\nアプリに戻ってログインを完了してください。'
          : 'Sign-in callback unavailable.',
    );
    await request.response.close();
    if (valid && !authorized.isCompleted) {
      if (code != null && code.length <= 512) {
        authorized.complete(code);
      } else if (request.uri.queryParameters.containsKey('error')) {
        authorized.completeError(StateError('Authorization canceled'));
      }
    }
  });
  try {
    final link = await client.auth.getOAuthSignInUrl(
      provider: OAuthProvider.google,
      redirectTo: callback.toString(),
      queryParams: {'prompt': 'select_account'},
    );
    if (!await launchUrl(
      Uri.parse(link.url),
      mode: LaunchMode.externalApplication,
    )) {
      throw StateError('Browser unavailable');
    }
    await client.auth.exchangeCodeForSession(
      await authorized.future.timeout(const Duration(minutes: 3)),
    );
  } finally {
    await listener.cancel();
    await server.close(force: true);
  }
}
