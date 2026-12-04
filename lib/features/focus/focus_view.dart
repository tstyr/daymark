import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../tasks/tasks.dart';
import 'ambient.dart';
import 'focus.dart';

String modeName(BuildContext context, FocusMode mode) => switch (mode) {
  FocusMode.pomodoro => context.l('ポモドーロ', 'Pomodoro'),
  FocusMode.stopwatch => context.l('ストップウォッチ', 'Stopwatch'),
  FocusMode.countdown => context.l('カウントダウン', 'Countdown'),
  FocusMode.flowtime => 'Flowtime',
};

String phaseName(BuildContext context, String phase) => switch (phase) {
  'shortBreak' => context.l('短い休憩', 'Short break'),
  'longBreak' => context.l('長い休憩', 'Long break'),
  _ => context.l('集中', 'Focus'),
};

class TimeDisplay extends StatelessWidget {
  const TimeDisplay(
    this.focus, {
    super.key,
    this.fallback = 1500,
    this.size = 44,
    this.color,
  });
  final FocusController focus;
  final int fallback;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: focus.tick,
    builder: (context, value, _) => Text(
      clockText(focus.active ? value : fallback),
      maxLines: 1,
      style: TextStyle(
        color: color,
        fontSize: size,
        height: 1.12,
        letterSpacing: -1.4,
        fontFeatures: const [FontFeature.tabularFigures()],
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class TimerControls extends StatelessWidget {
  const TimerControls(this.focus, {super.key, this.compact = false});
  final FocusController focus;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final timer = focus.timer;
    if (timer == null || !timer.active) return const SizedBox.shrink();
    final toggle = timer.paused ? 'resume' : 'pause';
    final label = timer.paused
        ? context.l('再開', 'Resume')
        : context.l('一時停止', 'Pause');
    final icon = timer.paused ? Icons.play_arrow_rounded : Icons.pause_rounded;
    return Wrap(
      spacing: compact ? 4 : 8,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        if (compact)
          IconButton(
            tooltip: label,
            onPressed: focus.busy ? null : () => focus.command(toggle),
            icon: Icon(icon),
          )
        else
          FilledButton.icon(
            onPressed: focus.busy ? null : () => focus.command(toggle),
            icon: Icon(icon),
            label: Text(label),
          ),
        if (compact)
          IconButton(
            tooltip: context.l('終了', 'End'),
            onPressed: focus.busy ? null : () => focus.command('end'),
            icon: const Icon(Icons.stop_rounded),
          )
        else
          OutlinedButton.icon(
            onPressed: focus.busy ? null : () => focus.command('end'),
            icon: const Icon(Icons.stop_rounded),
            label: Text(context.l('終了', 'End')),
          ),
        if (!compact && timer.mode == FocusMode.stopwatch) ...[
          OutlinedButton(
            onPressed: !timer.running || focus.busy
                ? null
                : () => focus.command('lap'),
            child: Text(context.l('ラップ', 'Lap')),
          ),
          OutlinedButton(
            onPressed: focus.busy ? null : () => focus.command('reset'),
            child: Text(context.l('リセット', 'Reset')),
          ),
        ],
      ],
    );
  }
}

class FocusBody extends ConsumerStatefulWidget {
  const FocusBody({super.key, required this.desktop});
  final bool desktop;
  @override
  ConsumerState<FocusBody> createState() => _FocusBodyState();
}

class _FocusBodyState extends ConsumerState<FocusBody> {
  FocusMode mode = FocusMode.pomodoro;
  String taskId = '', projectId = '';
  int minutes = 25;

  Future<void> _duration() async {
    final newTime = await editor<int>(context, MinutesEditor(minutes));
    if (newTime != null && mounted) setState(() => minutes = newTime);
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider);
    final focus = ref.watch(focusProvider);
    final prefs = workspace.preferences;
    final task = workspace.get(focus.timer?.taskId ?? taskId);
    final tasks = orderedTasks(
      workspace,
    ).where((task) => !task.flag('done')).toList();
    final projects = workspace.rows(Kind.project);
    final presets = workspace.rows(Kind.timerPreset);
    final timer = focus.timer;
    final shownMode = focus.active ? timer!.mode : mode;
    final fallback = switch (shownMode) {
      FocusMode.pomodoro => prefs.number('work', 25) * 60,
      FocusMode.countdown => minutes * 60,
      _ => 0,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 7,
          runSpacing: 6,
          children: [
            for (final candidate in FocusMode.values)
              ChoiceChip(
                label: Text(modeName(context, candidate)),
                selected: shownMode == candidate,
                onSelected: focus.active
                    ? null
                    : (_) => setState(() => mode = candidate),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Group(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 25),
          child: Column(
            children: [
              Icon(
                Icons.timer_outlined,
                color: context.colors.accent,
                size: 27,
              ),
              const SizedBox(height: 12),
              Text(
                focus.active
                    ? phaseName(context, timer!.phase)
                    : modeName(context, mode),
                style: TextStyle(
                  color: context.colors.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: TimeDisplay(focus, fallback: fallback, size: 78),
              ),
              const SizedBox(height: 6),
              if (task != null && focus.active)
                Text(
                  task.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.colors.muted),
                ),
              if (focus.active && timer!.mode == FocusMode.pomodoro)
                Text(
                  context.l(
                    '${timer.json['cycle']} 回完了',
                    '${timer.json['cycle']} rounds finished',
                  ),
                  style: TextStyle(color: context.colors.muted),
                ),
              const SizedBox(height: 18),
              if (focus.active)
                TimerControls(focus)
              else
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(context.l('開始', 'Start')),
                      onPressed: focus.busy
                          ? null
                          : () => focus.command('start', {
                              'mode': mode.name,
                              'taskId': taskId,
                              'projectId': task?.data['projectId'] ?? projectId,
                              'work': prefs.number('work', 25) * 60,
                              'short': prefs.number('short', 5) * 60,
                              'long': prefs.number('long', 15) * 60,
                              'rounds': prefs.number('rounds', 4),
                              'countdown': minutes * 60,
                              'autoBreak': prefs.flag('autoBreak'),
                              'autoWork': prefs.flag('autoWork'),
                            }),
                    ),
                    if (mode == FocusMode.countdown)
                      OutlinedButton(
                        onPressed: _duration,
                        child: Text(context.l('時間を設定', 'Set duration')),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                children: [
                  if (widget.desktop)
                    TextButton.icon(
                      onPressed: () => focus.mini(
                        task?.title ?? modeName(context, shownMode),
                      ),
                      icon: const Icon(
                        Icons.picture_in_picture_alt_outlined,
                        size: 17,
                      ),
                      label: Text(context.l('ミニタイマー', 'Mini timer')),
                    ),
                  TextButton.icon(
                    icon: const Icon(Icons.fullscreen_rounded, size: 18),
                    label: Text(context.l('全画面', 'Full screen')),
                    onPressed: () => showDialog<void>(
                      context: context,
                      useSafeArea: false,
                      builder: (_) => const _FullFocus(),
                    ),
                  ),
                ],
              ),
              if (focus.failed || focus.conflict)
                Text(
                  focus.deviceLocal
                      ? focus.conflict
                            ? context.l(
                                '別のウィンドウでタイマーが変更されました',
                                'Another window changed the timer',
                              )
                            : context.l(
                                'タイマーを端末に保存できませんでした',
                                'Could not save the timer to this device',
                              )
                      : focus.conflict
                      ? context.l(
                          '別の端末でタイマーが変更されました',
                          'Another device changed the timer',
                        )
                      : context.l(
                          'タイマー操作を確認できません。接続を再確認します。',
                          'Timer update unconfirmed. Reconnecting.',
                        ),
                  style: TextStyle(color: context.colors.warning),
                ),
              if (focus.active && timer!.mode == FocusMode.flowtime)
                ValueListenableBuilder<int>(
                  valueListenable: focus.tick,
                  builder: (context, seconds, _) {
                    final min = (seconds ~/ (60 * prefs.number('flowRatio', 5)))
                        .clamp(1, 30);
                    return Text(
                      context.l('休憩の目安 $min 分', 'Suggested break $min min'),
                      style: TextStyle(color: context.colors.muted),
                    );
                  },
                ),
            ],
          ),
        ),
        if (!focus.active) ...[
          const SizedBox(height: 18),
          Group(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: tasks.any((row) => row.id == taskId)
                      ? taskId
                      : '',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l('タスク', 'Task'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(context.l('なし', 'None')),
                    ),
                    for (final row in tasks)
                      DropdownMenuItem(
                        value: row.id,
                        child: Text(row.title, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) => setState(() => taskId = value ?? ''),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: projects.any((row) => row.id == projectId)
                      ? projectId
                      : '',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l('プロジェクト', 'Project'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(context.l('なし', 'None')),
                    ),
                    for (final row in projects)
                      DropdownMenuItem(
                        value: row.id,
                        child: Text(row.title, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: taskId.isNotEmpty
                      ? null
                      : (value) => setState(() => projectId = value ?? ''),
                ),
              ],
            ),
          ),
        ],
        if (!focus.active && mode == FocusMode.countdown) ...[
          const SizedBox(height: 20),
          SectionLabel(
            context.l('プリセット', 'Presets'),
            action: TextButton.icon(
              icon: const Icon(Icons.add_rounded, size: 17),
              onPressed: () => workspace.save(
                Record.create(Kind.timerPreset, {
                  'title': context.l('$minutes 分', '$minutes min'),
                  'minutes': minutes,
                }),
              ),
              label: Text(context.l('保存', 'Save')),
            ),
          ),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final preset in presets)
                InputChip(
                  label: Text(preset.title),
                  onPressed: () =>
                      setState(() => minutes = preset.number('minutes', 25)),
                  onDeleted: () => deleteRow(context, workspace, preset),
                ),
            ],
          ),
        ],
        if (focus.active && timer!.laps.isNotEmpty) ...[
          const SizedBox(height: 20),
          SectionLabel(context.l('ラップ', 'Laps')),
          Group(
            child: divided(context, [
              for (var index = 0; index < timer.laps.length; index++)
                ListTile(
                  title: Text(
                    context.l('ラップ ${index + 1}', 'Lap ${index + 1}'),
                  ),
                  trailing: Text(clockText(timer.laps[index])),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 20),
        SectionLabel(context.l('環境音', 'Ambient audio')),
        AmbientPanel(workspace, focus.ambient),
        const SizedBox(height: 20),
        SectionLabel(context.l('セッション履歴', 'Session history')),
        Group(
          child: focus.entries.isEmpty
              ? EmptyState(
                  context.l('まだ記録がありません', 'No sessions recorded'),
                  icon: Icons.history_rounded,
                )
              : divided(
                  context,
                  focus.entries
                      .take(12)
                      .map(
                        (entry) => ListTile(
                          leading: const Icon(Icons.history_rounded),
                          title: Text(
                            workspace
                                    .get(entry['task_id'] as String? ?? '')
                                    ?.title ??
                                phaseName(context, entry['phase'] as String),
                          ),
                          subtitle: Text(
                            formattedDate(
                              context,
                              DateTime.parse(
                                entry['ended_at'] as String,
                              ).toLocal(),
                            ),
                          ),
                          trailing: Text(clockText(entry['seconds'] as int)),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}

class MinutesEditor extends StatefulWidget {
  const MinutesEditor(this.initial, {super.key, this.limit = 1440, this.label});
  final int initial, limit;
  final String? label;
  @override
  State<MinutesEditor> createState() => _MinutesEditorState();
}

class _MinutesEditorState extends State<MinutesEditor> {
  final form = GlobalKey<FormState>();
  late final value = TextEditingController(text: '${widget.initial}');
  @override
  void dispose() {
    value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(22),
    child: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: value,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: widget.label ?? context.l('時間（分）', 'Duration (min)'),
            ),
            validator: (text) {
              final number = int.tryParse(text ?? '') ?? 0;
              return number >= 1 && number <= widget.limit
                  ? null
                  : '1—${widget.limit}';
            },
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, int.parse(value.text));
              }
            },
            child: Text(context.l('保存', 'Save')),
          ),
        ],
      ),
    ),
  );
}

class _FullFocus extends ConsumerWidget {
  const _FullFocus();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = ref.watch(focusProvider);
    return Dialog.fullscreen(
      backgroundColor: context.colors.canvas,
      child: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: 12,
              right: 12,
              child: IconButton(
                tooltip: context.l('閉じる', 'Close'),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (focus.timer != null)
                      Text(
                        phaseName(context, focus.timer!.phase),
                        style: TextStyle(
                          color: context.colors.muted,
                          fontSize: 18,
                        ),
                      ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: TimeDisplay(focus, fallback: 0, size: 120),
                    ),
                    const SizedBox(height: 18),
                    TimerControls(focus),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RunningBar extends ConsumerWidget {
  const RunningBar({super.key, required this.open});
  final VoidCallback open;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = ref.watch(focusProvider);
    if (!focus.active) return const SizedBox.shrink();
    return Material(
      color: context.colors.selection,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Row(
            children: [
              Icon(
                Icons.timer_outlined,
                size: 20,
                color: context.colors.accent,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(phaseName(context, focus.timer!.phase))),
              TimeDisplay(focus, size: 18),
              const SizedBox(width: 8),
              TimerControls(focus, compact: true),
            ],
          ),
        ),
      ),
    );
  }
}
