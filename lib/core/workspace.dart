import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'local_database.dart';
import 'local_workspace_storage.dart';
import 'modules.dart';
import 'reconnect.dart' if (dart.library.js_interop) 'reconnect_web.dart';
import 'record.dart';
import 'workspace_storage.dart';

final workspaceProvider = ChangeNotifierProvider<Workspace>(
  (ref) => throw StateError('Workspace required'),
);

class Mutation {
  Mutation(this.record, this.base, {String? operation})
    : operation = operation ?? newId();
  factory Mutation.fromJson(Map<String, dynamic> json) => Mutation(
    Record.fromJson(Map<String, dynamic>.from(json['row'] as Map)),
    json['base'] as int,
    operation: json['operation'] as String,
  );

  final Record record;
  final int base;
  final String operation;

  Map<String, dynamic> get request => {
    'id': record.id,
    'kind': record.kind.name,
    'payload': record.data,
    'expected': base,
    'deleted': record.deleted,
    'operation': operation,
  };

  Map<String, dynamic> toJson() => {
    'row': record.toJson(),
    'base': base,
    'operation': operation,
  };
}

enum WorkspaceSync {
  clean,
  pending,
  syncing,
  conflict,
  offline,
  error,
  storageError,
}

enum WorkspaceMode { local, cloud, demo }

class Workspace extends ChangeNotifier {
  Workspace.demo(Iterable<Record> seed)
    : mode = WorkspaceMode.demo,
      client = null,
      owner = 'demo',
      localStorage = null,
      _storage = const SecureWorkspaceStorage() {
    _server.addEntries(seed.map((row) => MapEntry(row.id, row)));
  }

  Workspace.cloud(
    SupabaseClient cloudClient,
    this.owner, {
    this._storage = const SecureWorkspaceStorage(),
  }) : mode = WorkspaceMode.cloud,
       client = cloudClient,
       localStorage = null;

  Workspace.local(LocalWorkspaceStorage storage)
    : mode = WorkspaceMode.local,
      client = null,
      owner = 'device-local',
      _storage = storage,
      localStorage = storage;

  final WorkspaceMode mode;
  final SupabaseClient? client;
  final String owner;
  final LocalWorkspaceStorage? localStorage;
  final WorkspaceStorage _storage;
  final _server = <String, Record>{};
  final _queue = <Mutation>[];
  final conflicts = <String, Record?>{};
  final _activeKinds = <Kind>{
    Kind.preference,
    Kind.task,
    Kind.project,
    Kind.event,
    Kind.habit,
    Kind.habitLog,
    Kind.deadline,
    Kind.studyDeck,
    Kind.studyCard,
    Kind.studyCardState,
    Kind.studyReview,
    Kind.studySession,
    Kind.studyPlan,
  };
  RealtimeChannel? _channel;
  Future<void> _stored = Future.value();
  Timer? _refresh;
  Timer? _poll;
  void Function()? _stopReconnect;
  Duration _retry = const Duration(seconds: 2);
  final _syncedThrough = <Kind, DateTime>{};
  bool _disposed = false;
  bool _working = false;
  bool _dirty = false;
  bool _syncClockAvailable = true;
  bool _cacheDisabled = false;
  DateTime? _nextExternalSync;
  bool ready = false;
  bool offline = false;
  bool _networkError = false;
  bool storageError = false;
  bool localConflict = false;
  String? localEpoch;
  int _localRevision = -1;
  List<({Record? before, Record after})> _localUnsaved = const [];
  DateTime? lastSync;

  bool get demo => mode == WorkspaceMode.demo;
  bool get cloud => mode == WorkspaceMode.cloud;
  bool get local => mode == WorkspaceMode.local;
  bool get hasUnsavedLocalEdits => _localUnsaved.isNotEmpty;
  int get pending => _queue.length;
  WorkspaceSync get syncStatus => switch ((
    storageError,
    conflicts.isNotEmpty,
    _working,
    offline,
    pending,
  )) {
    (true, _, _, _, _) => WorkspaceSync.storageError,
    (_, true, _, _, _) => WorkspaceSync.conflict,
    (_, _, true, _, _) => WorkspaceSync.syncing,
    (_, _, _, true, _) =>
      _networkError ? WorkspaceSync.offline : WorkspaceSync.error,
    (_, _, _, _, > 0) => WorkspaceSync.pending,
    _ => WorkspaceSync.clean,
  };
  String get _key => 'daymark.workspace.v1.$owner';

  Record? get(String id) =>
      _queue.where((mutation) => mutation.record.id == id).lastOrNull?.record ??
      _server[id];
  Record get preferences =>
      get(preferencesId) ?? const Record(preferencesId, Kind.preference, {});
  ModulePreferences get modules => ModulePreferences(preferences);

  List<Record> rows(Kind kind, {bool archived = false}) {
    final visible = {..._server};
    for (final mutation in _queue) {
      visible[mutation.record.id] = mutation.record;
    }
    return [
      for (final row in visible.values)
        if (row.kind == kind &&
            !row.deleted &&
            (archived || !row.flag('archived')))
          row,
    ];
  }

  Future<void> start() async {
    if (local) {
      await _readLocal();
      if (_disposed) return;
      _poll = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(sync()),
      );
    }
    if (cloud) {
      try {
        final raw = await _storage.read(_key);
        if (_disposed) return;
        if (raw != null) {
          final disk = jsonDecode(raw) as Map<String, dynamic>;
          final savedCursors = disk['syncedThrough'] as Map? ?? {};
          for (final kind in Kind.values) {
            final cursor = DateTime.tryParse(
              savedCursors[kind.name] as String? ??
                  (kind == Kind.studyReview
                      ? disk['studyReviewsThrough'] as String? ?? ''
                      : ''),
            );
            if (cursor != null) _syncedThrough[kind] = cursor;
          }
          for (final json in disk['rows'] as List) {
            final row = Record.fromJson(Map<String, dynamic>.from(json as Map));
            _server[row.id] = row;
          }
          _queue.addAll(
            (disk['queue'] as List).map(
              (json) =>
                  Mutation.fromJson(Map<String, dynamic>.from(json as Map)),
            ),
          );
          final savedConflicts = disk['conflicts'] as Map? ?? const {};
          for (final entry in savedConflicts.entries) {
            if (entry.key case final String id
                when _queue.any((mutation) => mutation.record.id == id)) {
              final row = entry.value;
              conflicts[id] = row == null
                  ? null
                  : Record.fromJson(Map<String, dynamic>.from(row as Map));
            }
          }
        }
      } catch (_) {
        storageError = true;
      }
      if (_disposed) return;
      if (AppConfig.realtimeEnabled) {
        _channel = client!.channel('workspace:$owner')
          ..onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'workspace_records',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user_id',
              value: owner,
            ),
            callback: (payload) {
              final name =
                  payload.newRecord['kind'] ?? payload.oldRecord['kind'];
              final kind = Kind.values
                  .where((item) => item.name == name)
                  .firstOrNull;
              if (kind == null || modules.enabled(moduleForKind(kind))) {
                _schedule();
              }
            },
          )
          ..subscribe((status, _) {
            if (status == RealtimeSubscribeStatus.subscribed) _schedule();
          });
      }
      _poll = Timer.periodic(
        const Duration(minutes: 2),
        (_) => unawaited(sync()),
      );
      _stopReconnect = watchReconnect(() => _schedule(Duration.zero));
    }
    ready = true;
    _notify();
    await sync();
  }

  void load(Iterable<Kind> kinds) {
    final before = _activeKinds.length;
    _activeKinds.addAll(kinds);
    if (_activeKinds.length != before) _schedule();
  }

  Future<List<Record>> exportRows() async {
    if (local) {
      return (await localStorage!.rows()).values.values
          .map(localStorage!.decodeRecord)
          .where((row) => !row.deleted)
          .toList();
    }
    if (cloud) {
      while (_working && !_disposed) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await sync(includeInactive: true);
      if (_disposed || offline) throw StateError('Workspace unavailable');
    }
    return [for (final kind in Kind.values) ...rows(kind, archived: true)];
  }

  Future<void> clearCache({bool force = false}) async {
    if (!cloud || (_queue.isNotEmpty && !force)) return;
    // An in-flight sync may finish after account deletion.
    if (force) _cacheDisabled = true;
    await _stored;
    await _storage.remove(_key);
    if (!force) {
      _server.clear();
      _syncedThrough.clear();
      _notify();
      await sync();
    }
  }

  Future<void> save(Record row, {bool basedOnEditorVersion = false}) async {
    if (local) {
      await _saveLocal([row], basedOnEditorVersion: basedOnEditorVersion);
      return;
    }
    final current = get(row.id);
    final base = basedOnEditorVersion ? row.version : current?.version ?? 0;
    final updated = row.change({}, version: base + 1);
    if (demo) {
      _server[row.id] = updated;
      _notify();
      return;
    }
    if (current != null && base != current.version) {
      conflicts[row.id] = _server[row.id];
    }
    _queue.add(Mutation(updated, base));
    _notify();
    await _persist();
    unawaited(sync());
  }

  Future<int> addRecords(Iterable<Record> rows) async {
    if (local) return _saveLocal(rows, insertOnly: true);
    var added = 0;
    final ids = {..._server.keys, ..._queue.map((entry) => entry.record.id)};
    for (final row in rows) {
      if (!ids.add(row.id)) continue;
      final record = row.change({}, version: 1);
      if (demo) {
        _server[row.id] = record;
      } else {
        _queue.add(Mutation(record, 0));
      }
      added++;
    }
    if (added == 0) return 0;
    _notify();
    if (!demo) {
      await _persist();
      unawaited(sync());
    }
    return added;
  }

  Future<void> saveMany(
    Iterable<Record> rows, {
    bool basedOnEditorVersion = false,
  }) async {
    if (local) {
      await _saveLocal(rows, basedOnEditorVersion: basedOnEditorVersion);
      return;
    }
    final current = {
      ..._server,
      for (final entry in _queue) entry.record.id: entry.record,
    };
    var changed = false;
    for (final row in rows) {
      final prior = current[row.id];
      final base = basedOnEditorVersion ? row.version : prior?.version ?? 0;
      final next = row.change({}, version: base + 1);
      current[row.id] = next;
      if (demo) {
        _server[row.id] = next;
      } else {
        if (prior != null && base != prior.version) {
          conflicts[row.id] = _server[row.id];
        }
        _queue.add(Mutation(next, base));
      }
      changed = true;
    }
    if (!changed) return;
    _notify();
    if (!demo) {
      await _persist();
      unawaited(sync());
    }
  }

  void _acceptMutation(Mutation mutation, Map result) {
    final remote = result['record'] == null
        ? null
        : Record.fromJson(Map<String, dynamic>.from(result['record'] as Map));
    final id = mutation.record.id;
    if (remote != null) _server[id] = remote;
    switch (result['status']) {
      case 'applied':
        _queue.remove(mutation);
      case 'conflict':
        if (mutation.record.kind == Kind.studyCardState ||
            (mutation.record.kind == Kind.studyReview && remote != null)) {
          // Review events are authoritative. A progress snapshot can be rebuilt.
          _queue.remove(mutation);
        } else {
          conflicts[id] = remote ?? _server[id];
        }
      default:
        throw StateError('Unexpected synchronization response');
    }
  }

  Future<void> resolve(String id, {required bool keepLocal}) async {
    if (!conflicts.containsKey(id)) return;
    final local = get(id);
    final remote = conflicts.remove(id);
    _queue.removeWhere((mutation) => mutation.record.id == id);
    if (remote != null) _server[id] = remote;
    if (keepLocal && local != null) {
      if (remote?.deleted == true && !local.deleted) {
        await save(Record.create(local.kind, local.data));
      } else {
        await save(local);
      }
    } else {
      _notify();
      await _persist();
    }
  }

  Future<void> sync({bool includeInactive = false}) async {
    if (local) {
      await refreshLocal();
      return;
    }
    if (!cloud || _disposed || _cacheDisabled || !ready) return;
    if (_working) {
      _dirty = true;
      return;
    }
    _working = true;
    _notify();
    _refresh?.cancel();
    try {
      await _stored;
      final pending = List.of(_queue);
      for (var index = 0; index < pending.length; index++) {
        final mutation = pending[index];
        if (_disposed) return;
        if (!_queue.contains(mutation) ||
            conflicts.containsKey(mutation.record.id)) {
          continue;
        }
        final row = mutation.record;
        if (row.kind.name.startsWith('study')) {
          final batch = [mutation];
          var bytes = utf8.encode(jsonEncode(mutation.request)).length;
          while (index + 1 < pending.length && batch.length < 32) {
            final next = pending[index + 1];
            if (!next.record.kind.name.startsWith('study') ||
                conflicts.containsKey(next.record.id) ||
                !_queue.contains(next) ||
                batch.any((entry) => entry.record.id == next.record.id)) {
              break;
            }
            final length = utf8.encode(jsonEncode(next.request)).length;
            if (bytes + length > 160000) break;
            bytes += length;
            batch.add(next);
            index++;
          }
          final results =
              await client!
                      .rpc(
                        'apply_study_mutations',
                        params: {
                          'p_rows': [for (final entry in batch) entry.request],
                        },
                      )
                      .timeout(const Duration(seconds: 20))
                  as List;
          if (_disposed) return;
          if (results.length != batch.length) {
            throw StateError('Unexpected study synchronization response');
          }
          for (var i = 0; i < batch.length; i++) {
            _acceptMutation(batch[i], results[i] as Map);
          }
          await _persist();
          continue;
        }
        final Map result;
        try {
          result =
              await client!
                      .rpc(
                        'apply_workspace_record',
                        params: {
                          'p_id': row.id,
                          'p_kind': row.kind.name,
                          'p_payload': row.data,
                          'p_expected': mutation.base,
                          'p_deleted': row.deleted,
                          'p_operation': mutation.operation,
                        },
                      )
                      .timeout(const Duration(seconds: 12))
                  as Map;
        } on PostgrestException catch (error) {
          if (!const [
            '22023',
            '23503',
            '23505',
            '23514',
            '42501',
          ].contains(error.code)) {
            rethrow;
          }
          conflicts[row.id] = _server[row.id];
          continue;
        }
        if (_disposed) return;
        _acceptMutation(mutation, result);
        await _persist();
      }

      DateTime? serverTime;
      if (_syncClockAvailable) {
        try {
          final value = await client!
              .rpc('workspace_sync_time')
              .timeout(const Duration(seconds: 12));
          serverTime = DateTime.parse(value as String);
        } on PostgrestException catch (error) {
          if (error.code != 'PGRST202' && error.code != '42883') rethrow;
          // Older self-hosted servers can still sync using record timestamps.
          _syncClockAvailable = false;
        }
      }
      final kinds = includeInactive ? Kind.values : _activeKinds.toList();
      for (final kind in kinds) {
        if (!includeInactive && !modules.enabled(moduleForKind(kind))) continue;
        const pageSize = 300;
        final through = _syncedThrough[kind];
        // Overlap catches updates committed after the previous read.
        final after = through?.subtract(const Duration(minutes: 15));
        var latest = through;
        String? pageTime, pageId;
        while (true) {
          var query = client!
              .from('workspace_records')
              .select('id,kind,payload,version,deleted_at,updated_at')
              .eq('user_id', owner)
              .eq('kind', kind.name);
          if (after != null) {
            query = query.gte('updated_at', after.toUtc().toIso8601String());
          }
          if (pageTime != null) {
            query = query.or(
              'updated_at.gt.$pageTime,and(updated_at.eq.$pageTime,id.gt.$pageId)',
            );
          }
          final results = await query
              .order('updated_at')
              .order('id')
              .limit(pageSize)
              .timeout(const Duration(seconds: 12));
          if (_disposed) return;
          for (final result in results) {
            final row = Record.fromJson(result);
            if ((_server[row.id]?.version ?? 0) <= row.version) {
              _server[row.id] = row;
            }
            final updated = DateTime.parse(result['updated_at'] as String);
            if (latest == null || updated.isAfter(latest)) {
              latest = updated;
            }
          }
          if (results.length < pageSize) break;
          pageTime = DateTime.parse(
            results.last['updated_at'] as String,
          ).toUtc().toIso8601String();
          pageId = results.last['id'] as String;
        }
        if (serverTime != null &&
            (latest == null || serverTime.isAfter(latest))) {
          latest = serverTime;
        }
        if (latest != null) _syncedThrough[kind] = latest;
      }
      offline = false;
      _networkError = false;
      lastSync = DateTime.now();
      if (_nextExternalSync == null || lastSync!.isAfter(_nextExternalSync!)) {
        _nextExternalSync = lastSync!.add(const Duration(minutes: 5));
        unawaited(_syncExternal());
      }
      _retry = const Duration(seconds: 2);
      await _persist();
    } catch (error) {
      offline = true;
      _networkError =
          error is TimeoutException || error is http.ClientException;
      _schedule(_retry);
      _retry = Duration(seconds: (_retry.inSeconds * 2).clamp(2, 120));
    } finally {
      _working = false;
      _notify();
      if (_dirty && !offline) {
        _dirty = false;
        _schedule();
      }
    }
  }

  Future<void> _syncExternal() async {
    for (final service in ['calendar', 'tasks']) {
      if (_disposed || !modules.enabled(ModuleId.integrations)) return;
      if (!AppConfig.googleSyncEnabled(service)) continue;
      try {
        final response = await client!.functions
            .invoke('google/status', body: {'service': service})
            .timeout(const Duration(seconds: 10));
        if (_disposed || !modules.enabled(ModuleId.integrations)) return;
        if (response.data case final Map status
            when status['linked'] == true && status['available'] != false) {
          await client!.functions
              .invoke('google/sync', body: {'service': service})
              .timeout(const Duration(seconds: 55));
        }
      } catch (_) {
        // Workspace synchronization is independent of optional providers.
      }
    }
  }

  Future<void> syncGoogleSoon(String service) async {
    if (!cloud ||
        _disposed ||
        !modules.enabled(ModuleId.integrations) ||
        !AppConfig.googleSyncEnabled(service)) {
      return;
    }
    try {
      await client!.functions
          .invoke('google/sync', body: {'service': service})
          .timeout(const Duration(seconds: 55));
      await sync();
    } catch (_) {
      // A rate limit or an offline device leaves the operation queued.
    }
  }

  void _schedule([Duration delay = const Duration(milliseconds: 380)]) {
    if (_disposed || !cloud) return;
    _refresh?.cancel();
    _refresh = Timer(delay, () => unawaited(sync()));
  }

  Future<void> _persist() {
    if (!cloud || _disposed || _cacheDisabled) return Future.value();
    final snapshot = jsonEncode({
      'syncedThrough': {
        for (final entry in _syncedThrough.entries)
          entry.key.name: entry.value.toUtc().toIso8601String(),
      },
      'rows': _server.values.map((row) => row.toJson()).toList(),
      'queue': _queue.map((m) => m.toJson()).toList(),
      'conflicts': {
        for (final entry in conflicts.entries) entry.key: entry.value?.toJson(),
      },
    });
    _stored = _stored.then((_) async {
      try {
        await _storage.write(_key, snapshot);
        storageError = false;
      } catch (_) {
        storageError = true;
        _notify();
      }
    });
    return _stored;
  }

  Future<T> _serializeLocal<T>(Future<T> Function() action) {
    final next = _stored.then((_) => action());
    _stored = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> _readLocal({bool force = false}) async {
    if (_disposed) return;
    try {
      if (!force && _localRevision >= 0) {
        final meta = await localStorage!.metadata();
        if (meta.revision == _localRevision && meta.epoch == localEpoch) return;
      }
      final snapshot = await localStorage!.rows();
      final rows = {
        for (final value in snapshot.values.values)
          localStorage!.decodeRecord(value),
      };
      if (_disposed) return;
      if (_localRevision >= 0 && snapshot.epoch != localEpoch) {
        _localUnsaved = const [];
        localConflict = false;
      }
      localEpoch = snapshot.epoch;
      _localRevision = snapshot.revision;
      _server
        ..clear()
        ..addEntries(rows.map((row) => MapEntry(row.id, row)));
      storageError = _localUnsaved.isNotEmpty;
      _notify();
    } catch (_) {
      storageError = true;
      _notify();
    }
  }

  Future<void> refreshLocal() async {
    if (_disposed || !local) return;
    await _serializeLocal(_readLocal);
  }

  Future<int> _saveLocal(
    Iterable<Record> rows, {
    bool insertOnly = false,
    bool basedOnEditorVersion = false,
  }) {
    final input = rows.toList();
    final epoch = localEpoch;
    return _serializeLocal(() async {
      if (_disposed || epoch != localEpoch) return 0;
      final changes = <String, ({Record? before, Record after})>{};
      for (final row in input) {
        final entry = changes[row.id];
        final before = entry == null ? _server[row.id] : entry.before;
        if (insertOnly && (before != null || entry != null)) continue;
        final base = before?.version ?? 0;
        if (basedOnEditorVersion && row.version != base) {
          _holdLocalEdits([
            for (final item in input) (before: _server[item.id], after: item),
          ]);
          localConflict = true;
          storageError = true;
          _notify();
          return 0;
        }
        changes[row.id] = (
          before: before,
          after: row.change({}, version: base + 1),
        );
      }
      if (changes.isEmpty) return 0;
      if (_localRevision < 0 || hasUnsavedLocalEdits) {
        _holdLocalEdits(changes.values);
        storageError = true;
        _notify();
        return 0;
      }
      return _commitLocal(epoch, changes.values.toList());
    });
  }

  void _holdLocalEdits(Iterable<({Record? before, Record after})> changes) {
    _localUnsaved = {
      for (final change in [..._localUnsaved, ...changes])
        change.after.id: change,
    }.values.toList();
  }

  Future<int> _commitLocal(
    String? epoch,
    List<({Record? before, Record after})> changes,
  ) async {
    final beforeRevision = _localRevision;
    try {
      await localStorage!.saveRows(epoch: epoch, mutations: changes);
      for (final edit in changes) {
        _server[edit.after.id] = edit.after;
      }
      if (identical(_localUnsaved, changes)) _localUnsaved = const [];
      localConflict = localConflict && hasUnsavedLocalEdits;
      storageError = hasUnsavedLocalEdits;
      _notify();
    } on LocalConflict {
      await _readLocal(force: true);
      if (epoch == localEpoch) _localUnsaved = changes;
      localConflict = true;
      storageError = true;
    } catch (_) {
      _localUnsaved = changes;
      storageError = true;
    }
    if (storageError) {
      _notify();
      return 0;
    }
    try {
      final meta = await localStorage!.metadata();
      if (meta.epoch == epoch && meta.revision == beforeRevision + 1) {
        _localRevision = meta.revision;
      } else {
        await _readLocal(force: true);
      }
    } catch (_) {
      // The commit succeeded. The next refresh can read its new revision.
    }
    return changes.length;
  }

  String get unsavedLocalJson =>
      jsonEncode(_localUnsaved.map((edit) => edit.after.toJson()).toList());

  Future<void> retryLocalSave() async {
    if (!local || localConflict) return;
    await _serializeLocal(() async {
      if (_localRevision < 0) await _readLocal(force: true);
      if (!_disposed && _localUnsaved.isNotEmpty) {
        await _commitLocal(localEpoch, _localUnsaved);
      }
    });
  }

  Future<void> discardUnsavedLocalEdits() async {
    if (!local) return;
    await _serializeLocal(() async {
      _localUnsaved = const [];
      localConflict = false;
      storageError = false;
      _notify();
    });
  }

  Future<void> waitForStorage() => _stored;

  Future<void> deleteLocalData() {
    final epoch = localEpoch;
    return _serializeLocal(() async {
      if (!local || _disposed || epoch != localEpoch) return;
      await localStorage!.clearWorkspace(epoch);
      await _readLocal(force: true);
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _refresh?.cancel();
    _poll?.cancel();
    _stopReconnect?.call();
    if (_channel != null) unawaited(client!.removeChannel(_channel!));
    super.dispose();
  }
}
