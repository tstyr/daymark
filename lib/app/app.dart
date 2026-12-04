import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/auth.dart';
import '../core/browser_auth.dart'
    if (dart.library.js_interop) '../core/browser_auth_web.dart';
import '../core/config.dart';
import '../core/local_database.dart';
import '../core/local_workspace_storage.dart';
import '../core/native_surface.dart';
import '../core/plugins.dart';
import '../core/record.dart';
import '../core/workspace.dart';
import '../design_system/components.dart';
import '../features/focus/focus.dart';
import 'demo.dart';
import 'shell.dart';
import 'theme.dart';

typedef Samples = List<Record> Function(BuildContext);

class DaymarkApp extends StatefulWidget {
  const DaymarkApp({
    super.key,
    this.samples,
    this.oauthReturn,
    this.openLocalStorage,
  });
  final Samples? samples;
  final Uri? oauthReturn;
  final Future<LocalWorkspaceStorage> Function()? openLocalStorage;

  @override
  State<DaymarkApp> createState() => _DaymarkAppState();
}

class _DaymarkAppState extends State<DaymarkApp> with WidgetsBindingObserver {
  Workspace? _workspace;
  FocusController? _focus;
  NativeSurface? _surface;
  SupabaseClient? _client;
  StreamSubscription<AuthState>? _auth;
  String? _owner;
  bool _starting = true;
  bool _error = false;
  bool _callbackFailed = false;
  bool _browser = false;
  Timer? _browserWait;
  Map<String, int> _deviceColors = const {};
  Future<LocalWorkspaceStorage>? _device;
  bool _deviceError = false;
  bool _returned = false;
  bool _selfHostedClient = false;
  static const _modeKey = 'app/workspace';
  static const _serverKey = 'app/server';

  Future<LocalWorkspaceStorage> _deviceStore() async {
    try {
      return await (_device ??=
          (widget.openLocalStorage ?? openLocalWorkspaceStorage)());
    } catch (_) {
      _device = null;
      rethrow;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
    unawaited(_readDeviceColors());
  }

  Future<void> _readDeviceColors() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final palette = await NativeSurface.androidColors();
    if (mounted && !mapEquals(_deviceColors, palette)) {
      setState(() => _deviceColors = palette);
    }
  }

  Future<void> _start() async {
    if (widget.samples != null) {
      setState(() => _starting = false);
      return;
    }
    try {
      final mode = await (await _deviceStore()).read(_modeKey);
      if (!mounted) return;
      if (mode == 'local') {
        _openLocal(await _deviceStore());
      } else if (widget.oauthReturn != null ||
          mode == 'cloud' ||
          mode == 'self-hosted') {
        await _prepareCloud(selfHosted: mode == 'self-hosted');
      } else if (mode == null) {
        // Keep the session on upgrades from builds bundled with a connection.
        if (!kIsWeb) await AppConfig.loadConnection();
        if (AppConfig.configured && await _sessionStorage.hasAccessToken()) {
          await _prepareCloud();
        }
      }
    } catch (_) {
      _deviceError = true;
      if (widget.oauthReturn != null) await _prepareCloud();
    }
    if (mounted) setState(() => _starting = false);
  }

  SecureSession get _sessionStorage =>
      SecureSession(base64Url.encode(utf8.encode(AppConfig.supabaseUrl)));

  Future<void> _prepareCloud({bool selfHosted = false}) async {
    if (_client != null) return;
    try {
      AppConfig.resetConnection();
      if (selfHosted) {
        final saved = await (await _deviceStore()).read(_serverKey);
        if (saved == null) throw const FormatException('Missing server');
        final server = jsonDecode(saved) as Map<String, dynamic>;
        if (!AppConfig.setSelfHostedConnection(
          server['url'] as String,
          server['key'] as String,
        )) {
          throw const FormatException('Invalid server');
        }
      } else {
        await AppConfig.loadConnection();
      }
      if (!mounted) return;
      if (AppConfig.configured) {
        await Supabase.initialize(
          url: AppConfig.supabaseUrl,
          publishableKey: AppConfig.publishableKey,
          debug: false,
          authOptions: FlutterAuthClientOptions(
            authFlowType: AuthFlowType.pkce,
            localStorage: _sessionStorage,
            pkceAsyncStorage: browserPkceStorage(const SecurePkce()),
            detectSessionInUri: !kIsWeb && Platform.isAndroid,
            detectSessionInUriPredicate: androidAuthCallback,
          ),
        );
        if (!mounted) return;
        _client = Supabase.instance.client;
        _selfHostedClient = selfHosted;
        _auth = _client!.auth.onAuthStateChange.listen(
          (change) => _sessionChanged(change.session),
          onError: (Object _) {
            if (_browser && mounted) {
              setState(() {
                _browser = false;
                _error = true;
              });
            }
          },
        );
        _sessionChanged(_client!.auth.currentSession);
        final returned = _returned ? null : widget.oauthReturn;
        _returned = true;
        if (returned != null) {
          try {
            if (webAuthCallback(returned, Uri.base)) {
              final result = await _client!.auth.exchangeCodeForSession(
                returned.queryParameters['code']!,
              );
              if (mounted) _sessionChanged(result.session);
            }
          } on AuthException {
            // An existing session remains usable when a second attempt fails.
          }
          if (_owner == null && (returned.hasQuery || returned.hasFragment)) {
            _error = true;
            _callbackFailed = true;
          }
        }
      }
    } catch (_) {
      _error = true;
    }
  }

  void _openLocal(LocalWorkspaceStorage storage) {
    final workspace = Workspace.local(storage);
    _open(workspace, FocusController.local(storage, workspace.owner));
  }

  Future<void> _chooseLocal() async {
    setState(() {
      _starting = true;
      _deviceError = false;
    });
    try {
      final storage = await _deviceStore();
      await storage.write(_modeKey, 'local');
      if (kIsWeb) unawaited(storage.database.requestPersistence());
      await _stopCloud();
      if (mounted) _openLocal(storage);
    } catch (_) {
      _deviceError = true;
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _demo(BuildContext context) {
    if (_workspace != null || !mounted) return;
    final workspace = Workspace.demo((widget.samples ?? demoRecords)(context));
    _open(workspace, FocusController(null, workspace.owner));
  }

  Future<void> _chooseDemo(BuildContext context) async {
    setState(() => _starting = true);
    try {
      await _stopCloud();
      if (context.mounted) _demo(context);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _chooseCloud({bool selfHosted = false}) async {
    setState(() {
      _starting = true;
      _error = false;
      _callbackFailed = false;
    });
    try {
      if (_client != null && _selfHostedClient != selfHosted) {
        await _stopCloud();
      }
      try {
        await (await _deviceStore()).write(
          _modeKey,
          selfHosted ? 'self-hosted' : 'cloud',
        );
      } catch (_) {
        if (selfHosted) rethrow;
      }
      await _prepareCloud(selfHosted: selfHosted);
      if (_client != null && _owner == null && AppConfig.googleLoginEnabled) {
        await _login();
      } else if (_client == null || !AppConfig.googleLoginEnabled) {
        _error = true;
      }
    } catch (_) {
      _error = true;
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<bool> _connectSelfHosted(String url, String key) async {
    if (!AppConfig.validSelfHostedConnection(url, key)) return false;
    await (await _deviceStore()).write(
      _serverKey,
      jsonEncode({'url': url, 'key': key}),
    );
    await _stopCloud();
    return true;
  }

  Future<void> _stopCloud() async {
    if (_client == null) return;
    _browserWait?.cancel();
    await _auth?.cancel();
    _auth = null;
    _owner = null;
    _client = null;
    await Supabase.instance.dispose();
  }

  Future<void> _switchWorkspace() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      await _workspace?.waitForStorage();
      await _focus?.waitForLocalStorage();
      if (!mounted || _workspace?.hasUnsavedLocalEdits == true) return;
      setState(_close);
      await _stopCloud();
      _error = false;
      _callbackFailed = false;
      _browser = false;
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _sessionChanged(Session? session) {
    final user = session?.user;
    final owner = user?.appMetadata['provider'] == 'google' ? user!.id : null;
    if (owner == _owner) return;
    _owner = owner;
    _browserWait?.cancel();
    if (owner == null) {
      _close();
      if (mounted) {
        setState(() {
          _browser = false;
          _error = false;
        });
      }
    } else {
      final client = _client;
      if (client != null) {
        _open(Workspace.cloud(client, owner), FocusController(client, owner));
      }
    }
  }

  void _open(Workspace workspace, FocusController focus) {
    _close();
    if (!mounted) return;
    setState(() {
      _workspace = workspace;
      _focus = focus;
      _surface = NativeSurface(workspace, focus);
      workspace.addListener(_preferencesChanged);
      _error = false;
      _browser = false;
    });
    final surface = _surface!;
    if (workspace.local) {
      unawaited(() async {
        await workspace.start();
        if (_workspace != workspace) return;
        await focus.start(workspace);
        if (_workspace == workspace) await surface.start();
      }());
    } else {
      unawaited(workspace.start());
      unawaited(focus.start(workspace));
      unawaited(surface.start());
    }
  }

  void _preferencesChanged() {
    final data = _workspace?.preferences.data;
    final next = (
      data?['theme'],
      data?['accent'],
      data?['language'],
      data?['textScale'],
      _workspace == null ? null : PluginCatalog(_workspace!.preferences).theme,
    );
    if (next != _appearance && mounted) {
      _appearance = next;
      setState(() {});
    }
  }

  (Object?, Object?, Object?, Object?, Object?) _appearance = (
    null,
    null,
    null,
    null,
    null,
  );

  void _close() {
    final previousWorkspace = _workspace;
    final previousFocus = _focus;
    previousWorkspace?.removeListener(_preferencesChanged);
    _workspace = null;
    _focus = null;
    unawaited(_surface?.close());
    _surface = null;
    _appearance = (null, null, null, null, null);
    if (previousWorkspace != null || previousFocus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        previousWorkspace?.dispose();
        previousFocus?.dispose();
      });
    }
  }

  Future<void> _login() async {
    if (_client == null || _browser) return;
    setState(() {
      _browser = true;
      _error = false;
      _callbackFailed = false;
    });
    try {
      await googleSignIn(_client!);
      if (mounted && _owner == null && !kIsWeb && Platform.isAndroid) {
        _browserWait = Timer(const Duration(seconds: 40), () {
          if (mounted) setState(() => _browser = false);
        });
      } else if (mounted && _owner == null) {
        setState(() => _browser = false);
      }
    } catch (_) {
      if (mounted && _owner == null) {
        setState(() {
          _browser = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _logout() async {
    try {
      await _client?.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      if (mounted) {
        _owner = null;
        setState(() {
          _close();
          _error = true;
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_readDeviceColors());
      unawaited(_workspace?.sync());
      unawaited(_focus?.refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _browserWait?.cancel();
    unawaited(_auth?.cancel());
    _workspace?.removeListener(_preferencesChanged);
    unawaited(_surface?.close());
    _workspace?.dispose();
    _focus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _workspace?.preferences;
    final pluginColor = prefs == null ? null : PluginCatalog(prefs).theme;
    final theme = switch (prefs?.string('theme')) {
      'light' => ThemeMode.light,
      'dark' || 'amoled' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final language = prefs?.string('language') ?? '';
    final locale = switch (language) {
      'ja' => const Locale('ja'),
      'en' => const Locale('en'),
      _ => null,
    };
    final scale = (prefs?.number('textScale', 100) ?? 100).clamp(90, 140) / 100;
    final app = MaterialApp(
      title: AppConfig.name,
      debugShowCheckedModeBanner: false,
      supportedLocales: const [Locale('en'), Locale('ja')],
      locale:
          locale ??
          (widget.samples == null || language == 'system'
              ? null
              : const Locale('ja')),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: daymarkTheme(
        Brightness.light,
        prefs?.string('accent') ?? '',
        android: !kIsWeb && Platform.isAndroid,
        extensionAccent: pluginColor,
        systemAccent: _deviceColors['light'] == null
            ? null
            : Color(_deviceColors['light']!),
      ),
      darkTheme: daymarkTheme(
        Brightness.dark,
        prefs?.string('accent') ?? '',
        pureBlack: prefs?.string('theme') == 'amoled',
        android: !kIsWeb && Platform.isAndroid,
        extensionAccent: pluginColor,
        systemAccent: _deviceColors['dark'] == null
            ? null
            : Color(_deviceColors['dark']!),
      ),
      themeMode: theme,
      builder: (context, child) {
        final surface = _surface;
        final japanese = context.ja;
        final dark = Theme.of(context).brightness == Brightness.dark;
        if (surface != null) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => surface.appearance(japanese: japanese, dark: dark),
          );
        }
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(
              MediaQuery.textScalerOf(context).scale(scale),
            ),
          ),
          child: child!,
        );
      },
      home: _workspace != null
          ? WorkspaceShell(
              key: ValueKey(_workspace!.owner),
              logout: _logout,
              switchWorkspace: widget.samples == null ? _switchWorkspace : null,
            )
          : Builder(
              builder: (context) {
                if (widget.samples != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _demo(context),
                  );
                }
                return LoginScreen(
                  starting: _starting || widget.samples != null,
                  error: _error,
                  deviceError: _deviceError,
                  callbackFailed: _callbackFailed,
                  browser: _browser,
                  local: _chooseLocal,
                  login: _chooseCloud,
                  demo: () => _chooseDemo(context),
                  connect: _connectSelfHosted,
                  selfHosted: () => _chooseCloud(selfHosted: true),
                );
              },
            ),
    );
    if (_workspace == null) return app;
    return ProviderScope(
      key: ValueKey(_workspace!.owner),
      overrides: [
        workspaceProvider.overrideWith((ref) => _workspace!),
        focusProvider.overrideWith((ref) => _focus!),
      ],
      child: app,
    );
  }
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({
    super.key,
    required this.starting,
    required this.error,
    required this.deviceError,
    this.callbackFailed = false,
    required this.browser,
    required this.login,
    required this.local,
    required this.demo,
    required this.connect,
    required this.selfHosted,
  });
  final bool starting, error, deviceError, browser, callbackFailed;
  final VoidCallback login, local, demo, selfHosted;
  final Future<bool> Function(String, String) connect;

  Future<void> _server(BuildContext context) async {
    final connected = await showDialog<bool>(
      context: context,
      builder: (context) => _SelfHostedDialog(connect),
    );
    if (connected == true && context.mounted) selfHosted();
  }

  Future<void> _policy(BuildContext context, bool terms) async {
    final target = Uri.tryParse(
      terms ? AppConfig.termsUrl : AppConfig.privacyUrl,
    );
    if (target != null &&
        target.scheme == 'https' &&
        await launchUrl(target, mode: LaunchMode.externalApplication)) {
      return;
    }
    if (!context.mounted) return;
    final title = terms
        ? context.l('利用条件', 'Terms')
        : context.l('プライバシー', 'Privacy');
    final body = terms
        ? context.l(
            '本ソフトウェアは MIT ライセンスで提供されます。利用するサーバーの条件については運営者に確認してください。',
            'This software is provided under the MIT License. Contact the server operator for service terms.',
          )
        : context.l(
            '認証と同期には設定された Supabase サーバーを使用します。Google API の権限は任意です。クラウドデータの取り扱いはサーバー運営者に確認してください。',
            'Authentication and sync use the configured Supabase server. Google API permission is optional. Contact the server operator for details about data handling.',
          );
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l('閉じる', 'Close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Group(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandMark(size: 64),
                  const SizedBox(height: 18),
                  Text(
                    AppConfig.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 29,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.7,
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (starting)
                    const CircularProgressIndicator()
                  else ...[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: local,
                        icon: const Icon(Icons.devices_outlined, size: 19),
                        label: Text(
                          context.l('アカウントなしで始める', 'Start without an account'),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        context.l(
                          'アカウント不要。データはこの端末に保存されます。',
                          'No account required. Data is saved on this device.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: !browser ? login : null,
                        icon: const Icon(Icons.login_rounded, size: 19),
                        label: Text(
                          browser
                              ? context.l(
                                  'ブラウザーで続ける',
                                  'Continue in your browser',
                                )
                              : context.l(
                                  'Google でログイン',
                                  'Sign in with Google',
                                ),
                        ),
                      ),
                    ),
                    Text(
                      context.l(
                        '公式クラウドはテストアカウント限定です。',
                        'Official cloud access is limited to testers.',
                      ),
                    ),
                    if (deviceError)
                      Text(
                        context.l(
                          '端末の保存領域を開けませんでした。',
                          'Could not open device storage.',
                        ),
                      ),
                    if (error)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Text(
                          callbackFailed
                              ? context.l(
                                  'Google ログインを完了できませんでした。このタブで、もう一度「Google でログイン」してください。',
                                  'Google sign-in could not finish. Start again in this tab.',
                                )
                              : context.l(
                                  'ログインを完了できませんでした。接続と認証設定を確認してください。',
                                  'Sign-in could not finish. Check your connection and settings.',
                                ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: context.colors.muted,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: demo,
                      child: Text(context.l('デモを試す', 'Try the demo')),
                    ),
                    TextButton(
                      onPressed: () => _server(context),
                      child: Text(
                        context.l(
                          '自分のサーバーを使う',
                          'Connect to a self-hosted server',
                        ),
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => _policy(context, false),
                          child: Text(context.l('プライバシー', 'Privacy')),
                        ),
                        TextButton(
                          onPressed: () => _policy(context, true),
                          child: Text(context.l('利用条件', 'Terms')),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _SelfHostedDialog extends StatefulWidget {
  const _SelfHostedDialog(this.connect);
  final Future<bool> Function(String, String) connect;

  @override
  State<_SelfHostedDialog> createState() => _SelfHostedDialogState();
}

class _SelfHostedDialogState extends State<_SelfHostedDialog> {
  String url = '', key = '';
  bool busy = false;
  String? error;

  Future<void> _submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (await widget.connect(url.trim(), key.trim())) {
        if (mounted) Navigator.pop(context, true);
        return;
      }
      if (mounted) {
        error = context.l(
          'Supabase URL と公開キーを確認してください。',
          'Check the Supabase URL and publishable key.',
        );
      }
    } catch (_) {
      if (mounted) {
        error = context.l(
          '端末に設定を保存できませんでした。',
          'Could not save server settings on this device.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.l('自分のサーバーを使う', 'Connect to a self-hosted server')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            enabled: !busy,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Supabase URL'),
            onChanged: (value) => url = value,
          ),
          TextField(
            enabled: !busy,
            decoration: InputDecoration(
              labelText: context.l('公開キー', 'Publishable key'),
            ),
            onChanged: (value) => key = value,
          ),
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: Text(context.l('キャンセル', 'Cancel')),
      ),
      FilledButton(
        onPressed: busy ? null : _submit,
        child: Text(context.l('接続する', 'Connect')),
      ),
    ],
  );
}
