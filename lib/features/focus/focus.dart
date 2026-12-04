import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/local_database.dart';
import '../../core/local_workspace_storage.dart';
import '../../core/modules.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import 'ambient.dart';

final focusProvider = ChangeNotifierProvider<FocusController>(
  (ref) => throw StateError('Timer required'),
);

enum FocusMode { pomodoro, stopwatch, countdown, flowtime }

class FocusState {
  FocusState(this.json);
  final Map<String, dynamic> json;
  int get version => json['version'] as int;
  String get state => json['state'] as String;
  bool get paused => state == 'paused';
  bool get running => state == 'running';
  bool get active => state != 'ended';
  FocusMode get mode => FocusMode.values.byName(json['mode'] as String);
  String get phase => json['phase'] as String;
  DateTime get anchor => DateTime.parse(json['anchor'] as String);
  int get accumulated => json['elapsed_seconds'] as int;
  int? get duration => json['duration_seconds'] as int?;
  String? get taskId => json['task_id'] as String?;
  List<int> get laps => (json['laps'] as List).cast<int>();
  int elapsed(DateTime instant) {
    final elapsed =
        accumulated +
        (running ? max(0, instant.difference(anchor).inSeconds) : 0);
    return min(elapsed.toInt(), duration ?? elapsed.toInt());
  }
}

String clockText(int seconds) {
  String two(int value) => value.toString().padLeft(2, '0');
  return seconds < 3600
      ? '${two(seconds ~/ 60)}:${two(seconds % 60)}'
      : '${two(seconds ~/ 3600)}:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}';
}

class FocusController extends ChangeNotifier {
  FocusController(this.client, this.owner) : _local = null, _deviceClock = null;
  FocusController.local(this._local, this.owner, {DateTime Function()? clock})
    : client = null,
      _deviceClock = clock ?? DateTime.now;
  final SupabaseClient? client;
  final String owner;
  final LocalWorkspaceStorage? _local;
  final DateTime Function()? _deviceClock;
  static const _stateKey = 'focus/state';
  static const _historyPrefix = 'focus/history/';
  String? _localState, _localEpoch;
  bool _readLocalOnce = false;
  Future<void>? _localRead;
  Future<void> _localWrite = Future.value();
  final tick = ValueNotifier<int>(0);
  final started = ValueNotifier<String?>(null);
  final ambient = AmbientMix();
  Workspace? _audioWorkspace;
  final _storage = const FlutterSecureStorage();
  static const _native = MethodChannel('dev.daymark.app/platform');
  final _watch = Stopwatch()..start();
  final entries = <Map<String, dynamic>>[];
  Timer? _ticker, _poll;
  RealtimeChannel? _channel;
  DateTime _serverAt = DateTime.now().toUtc();
  FocusState? timer;
  bool busy = false;
  bool failed = false;
  bool conflict = false;
  bool _disposed = false;
  bool _reading = false;
  bool _hydrated = false;
  bool _cacheDisabled = false;
  Future<void> _stored = Future.value();
  int? _lastAdvance;
  Map<String, dynamic>? _unconfirmed;

  DateTime get _now =>
      _deviceClock?.call().toUtc() ?? _serverAt.add(_watch.elapsed);
  bool get active => timer?.active ?? false;
  bool get deviceLocal => _local != null;
  String get _key => 'daymark.focus.v1.$owner';

  Future<void> start([Workspace? workspace]) async {
    _audioWorkspace = workspace;
    workspace?.addListener(_observeModule);
    if (_local != null) await _refreshLocal();
    if (_disposed) return;
    if (client == null) {
      _hydrated = true;
      _observeModule();
      return;
    }
    try {
      final raw = await _storage.read(key: _key);
      if (_disposed) return;
      if (raw != null) {
        final cached = jsonDecode(raw) as Map<String, dynamic>;
        _unconfirmed = (cached['operation'] as Map?)?.cast<String, dynamic>();
        final state = (cached['timer'] as Map?)?.cast<String, dynamic>();
        if (state != null) timer = FocusState(state);
        entries.addAll(
          (cached['history'] as List? ?? const []).whereType<Map>().map(
            (item) => item.cast<String, dynamic>(),
          ),
        );
        _project();
        _notify();
      }
    } catch (_) {
      // The authoritative state is read below.
    }
    if (_disposed) return;
    _hydrated = true;
    _observeModule();
  }

  bool get _enabled => _audioWorkspace?.modules.enabled(ModuleId.focus) ?? true;

  void _observeModule() {
    if (_disposed) return;
    _updateAudio();
    if (!_hydrated || _audioWorkspace?.ready == false) return;
    if (!_enabled) {
      _ticker?.cancel();
      _ticker = null;
      _poll?.cancel();
      _poll = null;
      final channel = _channel;
      _channel = null;
      if (channel != null) unawaited(client!.removeChannel(channel));
      return;
    }
    if (_ticker != null) return;
    _ticker = Timer.periodic(
      const Duration(milliseconds: 220),
      (_) => _project(),
    );
    if (_local != null) {
      _poll = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(refresh()),
      );
      unawaited(refresh());
      return;
    }
    if (client == null) return;
    if (AppConfig.realtimeEnabled) {
      _channel = client!.channel('timer:$owner')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'active_timers',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: owner,
          ),
          callback: (_) => unawaited(refresh()),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'focus_sessions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: owner,
          ),
          callback: (_) => unawaited(history()),
        )
        ..subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed) {
            unawaited(refresh());
          }
        });
    }
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(refresh());
      if (!AppConfig.realtimeEnabled) unawaited(history());
    });
    unawaited(refresh());
    unawaited(history());
  }

  Future<void> history() async {
    if (client == null || _disposed || !_enabled) return;
    try {
      final count = <Map<String, dynamic>>[];
      const page = 300;
      final since = DateTime.now()
          .toUtc()
          .subtract(const Duration(days: 370))
          .toIso8601String();
      for (var offset = 0; ; offset += page) {
        final fetched = await client!
            .from('focus_sessions')
            .select()
            .eq('user_id', owner)
            .gte('ended_at', since)
            .order('ended_at', ascending: false)
            .order('session_id')
            .order('interval_no')
            .range(offset, offset + page - 1)
            .timeout(const Duration(seconds: 10));
        if (_disposed || !_enabled) return;
        count.addAll(fetched);
        if (fetched.length < page) break;
      }
      entries
        ..clear()
        ..addAll(count);
      unawaited(_cache());
      _notify();
    } catch (_) {
      // The last successfully fetched history remains available.
    }
  }

  Future<void> refresh() async {
    if (_local != null) {
      if (_enabled) await _refreshLocal();
      return;
    }
    if (_disposed || !_enabled || client == null || busy || _reading) return;
    if (_unconfirmed != null) {
      await _send(_unconfirmed!);
      return;
    }
    _reading = true;
    try {
      final reply =
          await client!
                  .rpc('read_focus_timer')
                  .timeout(const Duration(seconds: 10))
              as Map;
      if (!_disposed && !busy) {
        _accept(reply);
        failed = false;
      }
    } catch (_) {
      failed = true;
    } finally {
      _reading = false;
      _notify();
    }
  }

  Future<void> command(
    String action, [
    Map<String, dynamic> options = const {},
  ]) async {
    if (_disposed || !_enabled) return;
    if (_local != null) {
      if (!_readLocalOnce) return;
      if (busy) {
        await _localWrite;
        return;
      }
      _localWrite = _commandLocal(action, options);
      await _localWrite;
      return;
    }
    if (busy) return;
    if (client == null) {
      _deviceCommand(action, options);
      if (action == 'start' && timer?.running == true) {
        started.value = timer?.json['session_id'] as String?;
      }
      _project();
      _notify();
      return;
    }
    if (_unconfirmed != null) {
      await _send(_unconfirmed!);
      return;
    }
    final request = <String, dynamic>{
      'p_command': action,
      'p_expected': timer?.version ?? 0,
      'p_operation': newId(),
      'p_options': options,
    };
    _unconfirmed = request;
    await _send(request);
  }

  Future<void> waitForLocalStorage() => _localWrite;

  Future<void> _refreshLocal() {
    if (_disposed || busy) return Future.value();
    return _localRead ??= _readLocalState().whenComplete(
      () => _localRead = null,
    );
  }

  Future<void> _readLocalState() async {
    _reading = true;
    var changed = false;
    try {
      final meta = await _local!.database.read(keys: {_stateKey});
      if (_disposed || busy) return;
      if (!_readLocalOnce ||
          failed ||
          meta.epoch != _localEpoch ||
          meta.values[_stateKey] != _localState) {
        final current = await _local.database.read(
          prefix: LocalWorkspaceStorage.focusPrefix,
        );
        if (_disposed || busy) return;
        final raw = current.values[_stateKey] as String?;
        final logs =
            [
              for (final entry in current.values.entries)
                if (entry.key.startsWith(_historyPrefix))
                  jsonDecode(entry.value as String) as Map<String, dynamic>,
            ]..sort(
              (a, b) =>
                  (b['ended_at'] as String).compareTo(a['ended_at'] as String),
            );
        timer = raw == null
            ? null
            : FocusState(jsonDecode(raw) as Map<String, dynamic>);
        entries
          ..clear()
          ..addAll(logs);
        _readLocalOnce = true;
        _localState = raw;
        _localEpoch = current.epoch;
        _lastAdvance = null;
        failed = false;
        changed = true;
      }
    } catch (_) {
      changed = !failed;
      failed = true;
    } finally {
      _reading = false;
      _project();
      if (changed) _notify();
    }
  }

  Future<void> _commandLocal(
    String action,
    Map<String, dynamic> options,
  ) async {
    final before = timer;
    final oldEntries = entries.length;
    busy = true;
    conflict = false;
    _notify();
    try {
      _deviceCommand(action, options);
      final next = timer;
      if (identical(before, next)) return;
      final entry = entries.length > oldEntries ? entries.removeAt(0) : null;
      timer = before;
      final state = jsonEncode(next!.json);
      await _local!.database.write(
        expected: {localEpochKey: _localEpoch, _stateKey: _localState},
        changes: {
          _stateKey: state,
          if (entry != null)
            '$_historyPrefix${before!.json['session_id']}/${before.version}':
                jsonEncode(entry),
        },
      );
      _localState = state;
      timer = next;
      if (entry != null) entries.insert(0, entry);
      failed = false;
      if (!_disposed && action == 'start' && next.running) {
        started.value = next.json['session_id'] as String?;
      }
    } catch (error) {
      timer = before;
      if (entries.length > oldEntries) entries.removeAt(0);
      conflict = error is LocalConflict;
      failed = !conflict;
    } finally {
      busy = false;
      if (conflict) {
        await _localRead;
        await _refreshLocal();
        _notify();
      } else {
        _project();
        _notify();
      }
    }
  }

  Future<void> _send(Map<String, dynamic> request) async {
    busy = true;
    conflict = false;
    _notify();
    try {
      await _cache();
      final reply =
          await client!
                  .rpc('command_focus_timer', params: request)
                  .timeout(const Duration(seconds: 10))
              as Map;
      if (_disposed) return;
      _unconfirmed = null;
      _accept(reply);
      if (request['p_command'] == 'start' &&
          reply['status'] != 'conflict' &&
          timer?.running == true) {
        started.value = timer?.json['session_id'] as String?;
      }
      failed = false;
      conflict =
          reply['status'] == 'conflict' && request['p_command'] != 'advance';
      if (['end', 'advance'].contains(request['p_command'])) {
        unawaited(history());
      }
    } on PostgrestException {
      _unconfirmed = null;
      failed = true;
      await _cache();
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      _notify();
    }
  }

  void _accept(Map reply) {
    final raw = (reply['timer'] as Map?)?.cast<String, dynamic>();
    if (raw != null && (raw['version'] as int) < (timer?.version ?? 0)) return;
    timer = raw == null ? null : FocusState(raw);
    _serverAt = DateTime.parse(reply['server_time'] as String);
    _watch.reset();
    _project();
    unawaited(_cache());
  }

  Future<void> _cache() async {
    if (_disposed || client == null || _cacheDisabled) return;
    final value = jsonEncode({
      'timer': timer?.json,
      'operation': _unconfirmed,
      'history': entries.take(1000).toList(),
    });
    _stored = _stored.then((_) async {
      try {
        await _storage.write(key: _key, value: value);
      } catch (_) {
        // Controls still reconcile with the server during the current run.
      }
    });
    await _stored;
  }

  Future<void> clearAccountCache() async {
    if (client == null) return;
    _cacheDisabled = true;
    await _stored;
    await _storage.delete(key: _key);
  }

  void _project() {
    if (_disposed) return;
    final t = timer;
    if (t == null || !t.active) {
      tick.value = 0;
      return;
    }
    final elapsed = t.elapsed(_now);
    tick.value = t.duration == null ? elapsed : max(0, t.duration! - elapsed);
    if (tick.value == 0 &&
        t.duration != null &&
        t.running &&
        !busy &&
        !_reading &&
        !failed &&
        _hydrated &&
        _audioWorkspace?.ready != false &&
        _lastAdvance != t.version) {
      _lastAdvance = t.version;
      unawaited(command('advance'));
    }
  }

  void _deviceCommand(String action, Map<String, dynamic> options) {
    final t = timer;
    final now = _now;
    final timestamp = now.toIso8601String();
    if (action == 'start' && !active) {
      final config = {
        'work': 1500,
        'short': 300,
        'long': 900,
        'rounds': 4,
        'countdown': 1500,
        ...options,
      };
      timer = FocusState({
        'session_id': newId(),
        'version': (t?.version ?? 0) + 1,
        'mode': options['mode'],
        'state': 'running',
        'phase': 'work',
        'anchor': timestamp,
        'started_at': timestamp,
        'duration_seconds': switch (options['mode']) {
          'pomodoro' => config['work'],
          'countdown' => config['countdown'],
          _ => null,
        },
        'elapsed_seconds': 0,
        'cycle': 0,
        'laps': <int>[],
        'task_id': options['taskId'],
        'project_id': options['projectId'],
        'config': config,
      });
      return;
    }
    if (t == null || !t.active) return;
    final elapsed = t.elapsed(now);
    final next = {...t.json, 'version': t.version + 1};
    switch (action) {
      case 'pause' when t.running:
        next.addAll({
          'state': 'paused',
          'anchor': timestamp,
          'elapsed_seconds': elapsed,
        });
      case 'resume' when t.paused:
        next.addAll({'state': 'running', 'anchor': timestamp});
      case 'lap' when t.running && t.mode == FocusMode.stopwatch:
        next['laps'] = [...t.laps, elapsed];
      case 'reset':
        next.addAll({
          'anchor': timestamp,
          'started_at': timestamp,
          'elapsed_seconds': 0,
          'laps': <int>[],
        });
      case 'end' || 'advance':
        if (elapsed != 0) {
          final ended = action == 'advance' && t.duration != null
              ? t.anchor.add(Duration(seconds: t.duration! - t.accumulated))
              : now;
          entries.insert(0, {
            'seconds': elapsed,
            'ended_at': ended.toIso8601String(),
            'phase': t.phase,
            'mode': t.mode.name,
            'task_id': t.taskId,
            'completed': t.duration == elapsed,
            'project_id': t.json['project_id'],
          });
        }
        if (action == 'advance' && t.mode == FocusMode.pomodoro) {
          final config = t.json['config'] as Map;
          final work = t.phase == 'work';
          final cycle = (t.json['cycle'] as int) + (work ? 1 : 0);
          final long = cycle % (config['rounds'] as int) == 0;
          next.addAll({
            'phase': work ? (long ? 'longBreak' : 'shortBreak') : 'work',
            'cycle': cycle,
            'duration_seconds':
                config[work ? (long ? 'long' : 'short') : 'work'],
            'state': config[work ? 'autoBreak' : 'autoWork'] == true
                ? 'running'
                : 'paused',
            'anchor': timestamp,
            'started_at': timestamp,
            'elapsed_seconds': 0,
          });
        } else {
          next.addAll({
            'state': 'ended',
            'anchor': timestamp,
            'elapsed_seconds': elapsed,
          });
        }
      default:
        return;
    }
    timer = FocusState(next);
  }

  Future<void> mini(String label) async {
    try {
      await _native.invokeMethod<void>('showMini', label);
    } on MissingPluginException {
      // This window is available only in the Windows runner.
    }
  }

  void _updateAudio() {
    final workspace = _audioWorkspace;
    if (workspace == null || _disposed) return;
    ambient.apply(
      workspace.preferences,
      _enabled && timer?.running == true && timer?.phase == 'work',
      _enabled && active && timer?.phase != 'work',
    );
  }

  void _notify() {
    if (!_disposed) {
      _updateAudio();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _audioWorkspace?.removeListener(_observeModule);
    ambient.close();
    _ticker?.cancel();
    _poll?.cancel();
    tick.dispose();
    started.dispose();
    if (_channel != null) unawaited(client!.removeChannel(_channel!));
    super.dispose();
  }
}
