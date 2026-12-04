import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../features/calendar/calendar.dart' show eventsFor;
import '../features/focus/focus.dart';
import '../features/planning/planning.dart'
    show habitScheduled, recordedHabit, setHabit;
import '../features/tasks/tasks.dart' show toggleTask;
import 'modules.dart';
import 'record.dart';
import 'workspace.dart';

class NativeSurface {
  NativeSurface(this.workspace, this.focus);
  final Workspace workspace;
  final FocusController focus;
  static const channel = MethodChannel('dev.daymark.app/platform');
  static final quickAdd = ValueNotifier<int>(0);
  static final openFocus = ValueNotifier<int>(0);
  static final studyImport = ValueNotifier<String?>(null);
  bool _closed = false;
  bool _ja = false, _dark = false;
  String? _device;
  Map<String, Object?>? _last;

  static Future<Map<String, int>> androidColors() async {
    try {
      return await channel.invokeMapMethod<String, int>('androidColors') ??
          const {};
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  Future<void> start() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isWindows)) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'action' && call.arguments is String) {
        await _action(call.arguments as String);
      }
      if (call.method == 'studyImportReady') await _takeStudyImport();
    });
    workspace.addListener(update);
    focus.addListener(update);
    if (!workspace.demo) {
      const store = FlutterSecureStorage();
      try {
        final stored = await store.read(key: 'daymark.device.v1');
        final value = stored ?? newId();
        if (stored == null) {
          await store.write(key: 'daymark.device.v1', value: value);
        }
        if (!_closed) _device = value;
      } catch (_) {
        // Device-specific notifications remain off.
      }
    }
    if (_closed) return;
    update();
    try {
      final pending = await channel.invokeMethod<String>('consumeAction');
      if (pending != null) await _action(pending);
      await _takeStudyImport();
    } on MissingPluginException {
      // The widget-test runner has no platform channel.
    }
  }

  Future<void> _takeStudyImport() async {
    if (!Platform.isAndroid ||
        _closed ||
        workspace.demo ||
        !workspace.modules.enabled(ModuleId.study)) {
      return;
    }
    try {
      final data = await channel.invokeMethod<Uint8List>('consumeStudyImport');
      if (_closed || data == null || data.length > 1572864) return;
      studyImport.value = utf8.decode(data);
    } on FormatException {
      // Ignore data that is not UTF-8.
    }
  }

  void appearance({required bool japanese, required bool dark}) {
    if (japanese == _ja && dark == _dark) return;
    _ja = japanese;
    _dark = dark;
    update();
  }

  Future<void> _action(String action) async {
    if (_closed) return;
    if (action == 'quick') {
      if (workspace.modules.enabled(ModuleId.planning)) quickAdd.value++;
      return;
    }
    if (action == 'openFocus') {
      if (workspace.modules.enabled(ModuleId.focus)) openFocus.value++;
      return;
    }
    if (['pause', 'resume', 'end'].contains(action)) {
      if (focus.active) await focus.command(action);
      return;
    }
    final parts = action.split(':');
    if (parts.length != 2) return;
    final row = workspace.get(parts[1]);
    if (row == null || row.deleted) return;
    if (!workspace.modules.enabled(moduleForKind(row.kind))) return;
    if (parts.first == 'task' && row.kind == Kind.task && !row.flag('done')) {
      await toggleTask(workspace, row);
    } else if (parts.first == 'habit' && row.kind == Kind.habit) {
      final day = DateTime.now();
      if (habitScheduled(row, day) &&
          recordedHabit(workspace, row, day) < row.number('goal', 1)) {
        await setHabit(workspace, row, day, row.number('goal', 1));
      }
    }
  }

  void update() {
    if (kIsWeb ||
        _closed ||
        !workspace.ready ||
        (!Platform.isAndroid && !Platform.isWindows)) {
      return;
    }
    final focusEnabled = workspace.modules.enabled(ModuleId.focus);
    final timer = focusEnabled ? focus.timer : null;
    final prefs = workspace.preferences;
    final now = DateTime.now();
    final today = dayKey(now);
    final data = <String, Object?>{
      'japanese': _ja,
      'dark': _dark,
      'active': timer?.active == true,
      'running': timer?.running == true,
      'countdown': timer?.duration != null,
      'seconds': focus.tick.value,
      'version': timer?.version ?? 0,
      'title': workspace.get(timer?.taskId ?? '')?.title ?? '',
      'phase': timer?.phase ?? '',
      'notify':
          focusEnabled &&
          (workspace.demo
              ? prefs.flag('demoNotifications')
              : _device != null &&
                    prefs.string('notificationDevice') == _device),
      'sound': !prefs.flag('muteNotification'),
    };
    if (Platform.isAndroid && !workspace.demo) {
      final task = workspace
          .rows(Kind.task)
          .where((row) => !row.flag('done') && row.string('date') == today)
          .firstOrNull;
      final habits = workspace
          .rows(Kind.habit)
          .where(
            (row) =>
                habitScheduled(row, now) &&
                recordedHabit(workspace, row, now) < row.number('goal', 1),
          );
      final habit = habits.firstOrNull;
      final deadline =
          (workspace
                  .rows(Kind.deadline)
                  .where(
                    (row) =>
                        !row.flag('done') &&
                        row.time('due')?.isAfter(now) == true,
                  )
                  .toList()
                ..sort((a, b) => a.string('due').compareTo(b.string('due'))))
              .firstOrNull;
      final event = eventsFor(
        workspace.rows(Kind.event),
        now,
      ).where((row) => row.time('end')?.isAfter(now) == true).firstOrNull;
      data.addAll({
        'task': workspace.modules.enabled(ModuleId.planning)
            ? task?.title
            : null,
        'taskId': workspace.modules.enabled(ModuleId.planning)
            ? task?.id
            : null,
        'habit': workspace.modules.enabled(ModuleId.habits)
            ? habit?.title
            : null,
        'habitId': workspace.modules.enabled(ModuleId.habits)
            ? habit?.id
            : null,
        'deadline': workspace.modules.enabled(ModuleId.planning)
            ? deadline?.title
            : null,
        'deadlineDate': workspace.modules.enabled(ModuleId.planning)
            ? deadline?.time('due')?.toIso8601String()
            : null,
        'event': workspace.modules.enabled(ModuleId.planning)
            ? event?.title
            : null,
      });
    }
    final previous = _last;
    if (previous != null &&
        data.entries.every(
          (entry) =>
              entry.key == 'seconds' || previous[entry.key] == entry.value,
        )) {
      return;
    }
    _last = data;
    unawaited(_invoke('updateSurface', data));
  }

  Future<void> close() async {
    _closed = true;
    workspace.removeListener(update);
    focus.removeListener(update);
    await _invoke('clearSurface');
  }

  static Future<void> designate(Workspace workspace) async {
    if (kIsWeb) return;
    if (workspace.demo) {
      await workspace.save(
        workspace.preferences.change({
          'demoNotifications': !workspace.preferences.flag('demoNotifications'),
        }),
      );
      return;
    }
    const store = FlutterSecureStorage();
    final id = await store.read(key: 'daymark.device.v1');
    if (id == null) return;
    final current = workspace.preferences.string('notificationDevice');
    if (current != id && Platform.isAndroid) {
      await _invoke('requestNotifications');
    }
    await workspace.save(
      workspace.preferences.change({
        'notificationDevice': current == id ? null : id,
      }),
    );
  }

  static Future<void> _invoke(String method, [Object? arg]) async {
    if (kIsWeb) return;
    try {
      await channel.invokeMethod<void>(method, arg);
    } on MissingPluginException {
      // Platform not present in widget tests.
    } on PlatformException {
      // Platform presentation is independent of the timer and cached workspace.
    }
  }
}
