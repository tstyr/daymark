import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../focus/focus.dart';
import '../tasks/tasks.dart';

String kindName(BuildContext context, Kind kind) => switch (kind) {
  Kind.habit => context.l('習慣', 'Habit'),
  Kind.deadline => context.l('締切', 'Deadline'),
  Kind.project => context.l('プロジェクト', 'Project'),
  Kind.task => context.l('タスク', 'Task'),
  Kind.note => context.l('ノート', 'Note'),
  Kind.event => context.l('予定', 'Event'),
  _ => kind.name,
};

bool habitScheduled(Record habit, DateTime date) {
  final days = habit.strings('weekdays');
  return !habit.flag('paused') &&
      (days.isEmpty || days.contains('${date.weekday}'));
}

String habitLogId(Record habit, DateTime date) => const Uuid().v5(
  Namespace.url.value,
  'https://daymark.invalid/habit/${habit.id}/${dayKey(date)}',
);

int recordedHabit(Workspace workspace, Record habit, DateTime day) {
  final direct = workspace.get(habitLogId(habit, day));
  if (direct != null && !direct.deleted) return direct.number('value');
  return workspace
          .rows(Kind.habitLog)
          .where(
            (log) =>
                log.string('habitId') == habit.id &&
                log.string('date') == dayKey(day),
          )
          .firstOrNull
          ?.number('value') ??
      0;
}

int habitAmount(
  Workspace workspace,
  FocusController focus,
  Record habit,
  DateTime day,
) {
  final logged = recordedHabit(workspace, habit, day);
  final projectId = habit.string('projectId');
  if (projectId.isEmpty ||
      habit.string('unit') != 'minutes' ||
      !habit.flag('automatic')) {
    return logged;
  }
  final seconds = focus.entries
      .where(
        (entry) =>
            entry['project_id'] == projectId &&
            entry['phase'] == 'work' &&
            dayKey(DateTime.parse(entry['ended_at'] as String).toLocal()) ==
                dayKey(day),
      )
      .fold(0, (sum, entry) => sum + (entry['seconds'] as int));
  return logged + seconds ~/ 60;
}

Future<void> setHabit(
  Workspace workspace,
  Record habit,
  DateTime day,
  int value,
) {
  final id = habitLogId(habit, day);
  final current =
      workspace.get(id) ??
      workspace
          .rows(Kind.habitLog)
          .where(
            (log) =>
                log.string('habitId') == habit.id &&
                log.string('date') == dayKey(day),
          )
          .firstOrNull ??
      Record(id, Kind.habitLog, {'habitId': habit.id, 'date': dayKey(day)});
  return workspace.save(current.change({'value': value}, deleted: false));
}

String daysUntil(BuildContext context, Record item, {bool compact = false}) {
  final due = item.time('due');
  if (due == null) return '';
  if (item.flag('done')) return context.l('完了', 'Complete');
  final now = DateTime.now();
  final days = DateTime.utc(
    due.year,
    due.month,
    due.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  if (due.isBefore(now)) return context.l('期限切れ', 'Overdue');
  if (days == 0) return context.l('今日', 'Today');
  return compact ? 'D−$days' : context.l('あと $days 日', 'In $days days');
}

Future<void> editPlanning(
  BuildContext context,
  Workspace workspace,
  Kind kind, {
  Record? original,
}) => editor<void>(context, _PlanningEditor(workspace, kind, original));

class PlanningBody extends ConsumerWidget {
  const PlanningBody(this.kind, {super.key, this.query = '', this.openProject});
  final Kind kind;
  final String query;
  final ValueChanged<Record>? openProject;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final rows =
        workspace
            .rows(kind)
            .where(
              (row) => row.title.toLowerCase().contains(query.toLowerCase()),
            )
            .toList()
          ..sort((a, b) {
            if (a.flag('pinned') != b.flag('pinned')) {
              return a.flag('pinned') ? -1 : 1;
            }
            return switch (kind) {
              Kind.deadline => a.string('due').compareTo(b.string('due')),
              _ => a.title.compareTo(b.title),
            };
          });
    return Group(
      child: rows.isEmpty
          ? EmptyState(
              context.l('まだ登録されていません', 'Nothing added yet'),
              icon: kindIcon(kind),
            )
          : divided(context, [
              for (final row in rows)
                switch (kind) {
                  Kind.habit => HabitRow(row, history: true),
                  Kind.deadline => DeadlineRow(row),
                  _ => ListTile(
                    leading: Icon(
                      Icons.folder_outlined,
                      color: Color(
                        row.number('color', context.colors.accent.toARGB32()),
                      ),
                    ),
                    title: Text(row.title),
                    subtitle: Text(
                      context.l(
                        '${workspace.rows(Kind.task).where((task) => task.string('projectId') == row.id).length} 件のタスク',
                        '${workspace.rows(Kind.task).where((task) => task.string('projectId') == row.id).length} tasks',
                      ),
                    ),
                    onTap: () => openProject?.call(row),
                    trailing: IconButton(
                      tooltip: context.l('編集', 'Edit'),
                      onPressed: () =>
                          editPlanning(context, workspace, kind, original: row),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                  ),
                },
            ]),
    );
  }
}

class HabitRow extends ConsumerWidget {
  const HabitRow(this.habit, {super.key, this.history = false});
  final Record habit;
  final bool history;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final focus = ref.watch(focusProvider);
    final today = DateTime.now();
    final value = habitAmount(workspace, focus, habit, today);
    final goal = habit.number('goal', 1);
    final done = value >= goal;
    final unit = habit.string('unit') == 'minutes'
        ? context.l('分', 'min')
        : context.l('回', 'times');
    return ListTile(
      minLeadingWidth: 28,
      horizontalTitleGap: 8,
      contentPadding: const EdgeInsets.only(left: 8, right: 12),
      leading: Checkbox(
        value: done,
        activeColor: context.colors.success,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        onChanged: habit.flag('paused')
            ? null
            : (_) {
                HapticFeedback.selectionClick();
                final manual = recordedHabit(workspace, habit, today);
                unawaited(
                  setHabit(
                    workspace,
                    habit,
                    today,
                    done ? 0 : (goal - value + manual).clamp(0, goal),
                  ),
                );
              },
      ),
      title: Text(
        habit.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: history
          ? Text(
              habit.flag('paused')
                  ? context.l('休止中', 'Paused')
                  : '$value / $goal $unit',
            )
          : null,
      trailing: history
          ? IconButton(
              tooltip: context.l('履歴', 'History'),
              icon: const Icon(Icons.history_rounded),
              onPressed: () => editor<void>(context, _HabitHistory(habit)),
            )
          : null,
      onTap: () =>
          editPlanning(context, workspace, Kind.habit, original: habit),
    );
  }
}

class _HabitHistory extends ConsumerWidget {
  const _HabitHistory(this.habit);
  final Record habit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final focus = ref.watch(focusProvider);
    final now = DateTime.now();
    final goal = habit.number('goal', 1);
    var streak = 0;
    for (var day = 0; day < 365; day++) {
      final date = shiftDay(now, -day);
      if (!habitScheduled(habit, date)) continue;
      if (habitAmount(workspace, focus, habit, date) >= goal) {
        streak++;
      } else if (day != 0) {
        break;
      }
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(habit.title),
          Text(
            context.l('継続 $streak 日', '$streak scheduled days in a row'),
            style: TextStyle(color: context.colors.muted),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var day = 27; day >= 0; day--)
                Builder(
                  builder: (context) {
                    final date = shiftDay(now, -day);
                    final complete =
                        habitAmount(workspace, focus, habit, date) >= goal;
                    return Tooltip(
                      message: formattedDate(context, date),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: complete
                              ? context.colors.selection
                              : null,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(44, 44),
                        ),
                        onPressed: () => setHabit(
                          workspace,
                          habit,
                          date,
                          complete ? 0 : goal,
                        ),
                        child: Text('${date.day}'),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class DeadlineRow extends ConsumerWidget {
  const DeadlineRow(this.deadline, {super.key});
  final Record deadline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final date = deadline.time('due');
    final p = context.colors;
    return ListTile(
      minLeadingWidth: 30,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: p.selection,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          deadline.flag('pinned')
              ? Icons.push_pin_outlined
              : Icons.flag_outlined,
          size: 17,
          color: p.accent,
        ),
      ),
      title: Text(
        deadline.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: date == null
          ? null
          : Text(
              formattedDate(context, date),
              style: TextStyle(color: p.muted, fontSize: 12),
            ),
      trailing: Text(
        daysUntil(
          context,
          deadline,
          compact: workspace.preferences.flag('deadlineCompact'),
        ),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: deadline.flag('done')
              ? p.success
              : (date?.isBefore(DateTime.now()) == true ? p.danger : p.accent),
        ),
      ),
      onTap: () =>
          editPlanning(context, workspace, Kind.deadline, original: deadline),
    );
  }
}

class _PlanningEditor extends StatefulWidget {
  const _PlanningEditor(this.workspace, this.kind, this.original);
  final Workspace workspace;
  final Kind kind;
  final Record? original;
  @override
  State<_PlanningEditor> createState() => _PlanningEditorState();
}

class _PlanningEditorState extends State<_PlanningEditor> {
  late final TextEditingController title, goal;
  final form = GlobalKey<FormState>();
  DateTime? due;
  late String unit, projectId, taskId;
  late int color;
  late bool done, pin, paused, automatic;
  late Set<String> weekdays;
  static const colors = [
    0xff3569d9,
    0xff7975bd,
    0xff3f8c71,
    0xffae7044,
    0xff70757e,
  ];

  @override
  void initState() {
    super.initState();
    final row = widget.original;
    title = TextEditingController(text: row?.title);
    goal = TextEditingController(text: '${row?.number('goal', 1) ?? 1}');
    due = row?.time('due');
    unit = row?.string('unit', 'count') ?? 'count';
    projectId = row?.string('projectId') ?? '';
    taskId = row?.string('taskId') ?? '';
    color = row?.number('color', colors.first) ?? colors.first;
    done = row?.flag('done') ?? false;
    pin = row?.flag('pinned') ?? false;
    paused = row?.flag('paused') ?? false;
    automatic = row?.flag('automatic') ?? false;
    weekdays = row?.strings('weekdays').toSet() ?? {};
  }

  Future<void> _date() async {
    final day = await showDatePicker(
      context: context,
      initialDate: due ?? DateTime.now(),
      firstDate: DateTime(1950),
      lastDate: DateTime(2150),
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: due == null
          ? const TimeOfDay(hour: 18, minute: 0)
          : TimeOfDay.fromDateTime(due!),
    );
    if (!mounted || time == null) return;
    setState(
      () =>
          due = DateTime(day.year, day.month, day.day, time.hour, time.minute),
    );
  }

  @override
  void dispose() {
    title.dispose();
    goal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final noun = kindName(context, kind);
    final projects = widget.workspace.rows(Kind.project);
    final tasks = orderedTasks(widget.workspace);
    final days = context.ja
        ? ['月', '火', '水', '木', '金', '土', '日']
        : ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(
                widget.original == null
                    ? context.l('$noun を追加', 'Add ${noun.toLowerCase()}')
                    : noun,
              ),
              TextFormField(
                controller: title,
                autofocus: widget.original == null,
                maxLength: 240,
                decoration: InputDecoration(
                  labelText: context.l('名前', 'Name'),
                  counterText: '',
                ),
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : context.l('名前を入力してください', 'Enter a name'),
              ),
              const SizedBox(height: 12),
              if (kind == Kind.project)
                Wrap(
                  spacing: 5,
                  children: [
                    for (final (index, shade) in colors.indexed)
                      IconButton(
                        tooltip: context.l(
                          '色 ${index + 1}',
                          'Color ${index + 1}',
                        ),
                        onPressed: () => setState(() => color = shade),
                        icon: Icon(
                          shade == color ? Icons.check_circle : Icons.circle,
                          color: Color(shade),
                        ),
                      ),
                  ],
                ),
              if (kind != Kind.project)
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
                  onChanged: (value) => setState(() => projectId = value ?? ''),
                ),
              if (kind == Kind.habit) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: goal,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                        decoration: InputDecoration(
                          labelText: context.l('目標', 'Goal'),
                        ),
                        validator: (value) =>
                            (int.tryParse(value ?? '') ?? 0) > 0
                            ? null
                            : '1—9999',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: unit,
                        decoration: InputDecoration(
                          labelText: context.l('単位', 'Unit'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 'count',
                            child: Text(context.l('回数', 'Count')),
                          ),
                          DropdownMenuItem(
                            value: 'minutes',
                            child: Text(context.l('分', 'Minutes')),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => unit = value ?? 'count'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  context.l(
                    '曜日指定（選択なしは毎日）',
                    'Days of the week (empty means daily)',
                  ),
                ),
                Wrap(
                  spacing: 5,
                  children: [
                    for (final (index, day) in days.indexed)
                      FilterChip(
                        label: Text(day),
                        selected: weekdays.contains('${index + 1}'),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            weekdays.add('${index + 1}');
                          } else {
                            weekdays.remove('${index + 1}');
                          }
                        }),
                      ),
                  ],
                ),
                if (unit == 'minutes' && projectId.isNotEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.l('集中時間を自動集計', 'Count tracked focus time'),
                    ),
                    value: automatic,
                    onChanged: (value) => setState(() => automatic = value),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l('一時休止', 'Paused')),
                  value: paused,
                  onChanged: (value) => setState(() => paused = value),
                ),
              ],
              if (kind == Kind.deadline) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _date,
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    due == null
                        ? context.l('締切日時を指定', 'Set deadline')
                        : '${formattedDate(context, due!)}  ${TimeOfDay.fromDateTime(due!).format(context)}',
                  ),
                ),
                if (due != null)
                  Text(
                    daysUntil(
                      context,
                      Record('preview', kind, {
                        'due': due!.toIso8601String(),
                        'done': done,
                      }),
                    ),
                  ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: tasks.any((row) => row.id == taskId)
                      ? taskId
                      : '',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l('関連タスク', 'Related task'),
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
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l('ピン留め', 'Pin')),
                  value: pin,
                  onChanged: (value) => setState(() => pin = value),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l('完了', 'Complete')),
                  value: done,
                  onChanged: (value) => setState(() => done = value),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (widget.original != null)
                    TextButton(
                      onPressed: () {
                        deleteRow(context, widget.workspace, widget.original!);
                        Navigator.pop(context);
                      },
                      child: Text(context.l('削除', 'Delete')),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.l('キャンセル', 'Cancel')),
                  ),
                  FilledButton(
                    onPressed: kind == Kind.deadline && due == null
                        ? null
                        : () {
                            if (!form.currentState!.validate()) return;
                            final row =
                                widget.original ?? Record.create(kind, {});
                            unawaited(
                              widget.workspace.save(
                                row.change({
                                  'title': title.text.trim(),
                                  if (kind == Kind.project) 'color': color,
                                  if (kind != Kind.project)
                                    'projectId': projectId.isEmpty
                                        ? null
                                        : projectId,
                                  if (kind == Kind.habit) ...{
                                    'goal': int.parse(goal.text),
                                    'weekdays': weekdays.toList(),
                                    'unit': unit,
                                    'paused': paused,
                                    'automatic': automatic,
                                  },
                                  if (kind == Kind.deadline) ...{
                                    'due': due!.toUtc().toIso8601String(),
                                    'taskId': taskId.isEmpty ? null : taskId,
                                    'done': done,
                                    'pinned': pin,
                                  },
                                }),
                                basedOnEditorVersion: widget.original != null,
                              ),
                            );
                            Navigator.pop(context);
                          },
                    child: Text(context.l('保存', 'Save')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
