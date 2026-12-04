import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../focus/focus.dart';
import '../settings/classroom_assignment.dart';
import '../settings/google_record.dart';
import 'classroom_import.dart';
import 'classroom_import_data.dart';

String formattedDate(
  BuildContext context,
  DateTime date, {
  bool full = false,
}) => (full ? DateFormat.yMMMMEEEEd : DateFormat.MMMd)(
  Localizations.localeOf(context).toLanguageTag(),
).format(date);

IconData kindIcon(Kind kind) => switch (kind) {
  Kind.task => Icons.check_circle_outline_rounded,
  Kind.project => Icons.folder_outlined,
  Kind.event => Icons.calendar_today_outlined,
  Kind.habit => Icons.repeat_rounded,
  Kind.deadline => Icons.flag_outlined,
  Kind.note => Icons.sticky_note_2_outlined,
  Kind.timerPreset => Icons.timer_outlined,
  _ => Icons.tune_rounded,
};

class ClassroomImportLink extends StatelessWidget {
  const ClassroomImportLink(this.task, {super.key});
  final Record? task;

  @override
  Widget build(BuildContext context) {
    final link = classroomAssignmentUrl(
      task?.string('classroomImportUrl') ?? '',
    );
    if (link == null) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => launchUrl(link, mode: LaunchMode.externalApplication),
      icon: const Icon(Icons.open_in_new, size: 17),
      label: Text(context.l('Classroom で開く', 'Open in Classroom')),
    );
  }
}

Future<void> chooseTask(
  BuildContext context,
  Workspace workspace, {
  Record? task,
  Record? project,
}) => task != null && isClassroomTask(task)
    ? showClassroomAssignment(context, workspace, task)
    : editor<void>(
        context,
        TaskEditor(workspace: workspace, original: task, project: project),
      );

void deleteRow(BuildContext context, Workspace workspace, Record row) {
  unawaited(workspace.save(row.change({}, deleted: true)));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(context.l('削除しました', 'Deleted')),
        action: SnackBarAction(
          label: context.l('元に戻す', 'Undo'),
          onPressed: () => unawaited(workspace.save(row)),
        ),
      ),
    );
}

Future<void> toggleTask(Workspace workspace, Record row) async {
  final done = !row.flag('done');
  final now = DateTime.now();
  await workspace.save(
    row.change({
      'done': done,
      'completedAt': done ? now.toUtc().toIso8601String() : null,
    }),
  );
  final repeat = row.string('repeat');
  if (!done || repeat.isEmpty) return;
  final date = row.time('date') ?? now;
  final next = switch (repeat) {
    'daily' => shiftDay(date, 1),
    'weekly' => shiftDay(date, 7),
    _ => shiftDay(date, 30),
  };
  final dateKey = dayKey(next);
  final id = const Uuid().v5(
    Namespace.url.value,
    'https://daymark.invalid/recurrence/${row.id}/$dateKey',
  );
  if (workspace.get(id) != null) return;
  final oldDue = row.time('due');
  final due = oldDue == null
      ? null
      : DateTime(next.year, next.month, next.day, oldDue.hour, oldDue.minute);
  await workspace.save(
    Record(id, Kind.task, {
      ...row.data,
      'date': dateKey,
      'due': due?.toUtc().toIso8601String(),
      'done': false,
      'completedAt': null,
    }),
  );
}

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    super.key,
    required this.workspace,
    this.original,
    this.project,
  });
  final Workspace workspace;
  final Record? original, project;
  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title, _details, _estimate, _tags;
  DateTime? _date, _due;
  late String _project, _parent, _repeat;
  late int _priority;
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    final row = widget.original;
    _title = TextEditingController(text: row?.title);
    _details = TextEditingController(text: row?.string('details'));
    final estimate = row?.number('estimate') ?? 0;
    _estimate = TextEditingController(text: estimate > 0 ? '$estimate' : '');
    _tags = TextEditingController(text: row?.strings('tags').join(', '));
    _date = row?.time('date');
    _due = row?.time('due');
    _project = row?.string('projectId') ?? widget.project?.id ?? '';
    _parent = row?.string('parentId') ?? '';
    _repeat = row?.string('repeat') ?? '';
    _priority = row?.number('priority') ?? 0;
    _expanded = row != null;
  }

  Future<void> _pick(bool deadline) async {
    final now = DateTime.now();
    final value = deadline ? _due : _date;
    final date = await showDatePicker(
      context: context,
      initialDate: value ?? now,
      firstDate: DateTime(1950),
      lastDate: DateTime(2150),
    );
    if (date == null || !mounted) return;
    if (!deadline) {
      setState(() => _date = date);
      return;
    }
    final time = await showTimePicker(
      context: context,
      initialTime: value == null
          ? const TimeOfDay(hour: 18, minute: 0)
          : TimeOfDay.fromDateTime(value),
    );
    if (time == null || !mounted) return;
    setState(
      () => _due = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  void _interpret() {
    final value = QuickTask.parse(_title.text, DateTime.now());
    setState(() {
      _title.text = value.title;
      if (value.day != null) _date = DateTime.parse(value.day!);
      if (value.time != null) _due = value.time;
      if (value.minutes != null) _estimate.text = '${value.minutes}';
      _expanded = true;
    });
  }

  void _save() {
    if (widget.original?.flag('readOnly') == true) return;
    if (!_form.currentState!.validate()) return;
    final old =
        widget.original ??
        Record.create(Kind.task, {
          'position': widget.workspace.rows(Kind.task).length,
        });
    final changed = old.change({
      'title': _title.text.trim(),
      'details': _details.text.trim(),
      'date': _date == null ? null : dayKey(_date!),
      'due': _due?.toUtc().toIso8601String(),
      'projectId': _project.isEmpty ? null : _project,
      'parentId': _parent.isEmpty ? null : _parent,
      'priority': _priority,
      'repeat': _repeat,
      'estimate': int.tryParse(_estimate.text) ?? 0,
      'tags': _tags.text
          .split(RegExp(r'[,、]'))
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .take(20)
          .toSet()
          .toList(),
    });
    unawaited(
      widget.workspace.save(
        changed,
        basedOnEditorVersion: widget.original != null,
      ),
    );
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _estimate.dispose();
    _tags.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final original = widget.original;
    final projects = widget.workspace.rows(Kind.project);
    final parents = widget.workspace
        .rows(Kind.task)
        .where(
          (task) =>
              task.id != original?.id &&
              task.string('parentId') != original?.id,
        )
        .toList();
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                original == null
                    ? context.l('タスクを追加', 'Add task')
                    : context.l('タスクを編集', 'Edit task'),
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _title,
                autofocus: original == null,
                maxLength: 240,
                decoration: InputDecoration(
                  labelText: context.l('タスク名', 'Task name'),
                  counterText: '',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? context.l('名前を入力してください', 'Enter a name')
                    : null,
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  TextButton.icon(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                    ),
                    label: Text(context.l('詳細', 'Details')),
                  ),
                  if (original == null)
                    TextButton.icon(
                      onPressed: _interpret,
                      icon: const Icon(Icons.schedule_rounded, size: 17),
                      label: Text(
                        context.l('入力から日時を設定', 'Parse date and time'),
                      ),
                    ),
                  if (original?.flag('showClassroomDeadline') == true)
                    ClassroomImportLink(original),
                ],
              ),
              if (_expanded) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    InputChip(
                      label: Text(
                        _date == null
                            ? context.l('予定日', 'Scheduled date')
                            : formattedDate(context, _date!),
                      ),
                      avatar: const Icon(
                        Icons.calendar_today_outlined,
                        size: 16,
                      ),
                      onPressed: () => _pick(false),
                      onDeleted: _date == null
                          ? null
                          : () => setState(() => _date = null),
                    ),
                    InputChip(
                      label: Text(
                        _due == null
                            ? context.l('締切', 'Deadline')
                            : '${formattedDate(context, _due!)} ${TimeOfDay.fromDateTime(_due!).format(context)}',
                      ),
                      avatar: const Icon(Icons.flag_outlined, size: 16),
                      onPressed: () => _pick(true),
                      onDeleted: _due == null
                          ? null
                          : () => setState(() => _due = null),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: projects.any((row) => row.id == _project)
                      ? _project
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
                    for (final project in projects)
                      DropdownMenuItem(
                        value: project.id,
                        child: Text(
                          project.title,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _project = value ?? ''),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: parents.any((row) => row.id == _parent)
                      ? _parent
                      : '',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l('親タスク', 'Parent task'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(context.l('なし', 'None')),
                    ),
                    for (final parent in parents)
                      DropdownMenuItem(
                        value: parent.id,
                        child: Text(
                          parent.title,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => setState(() => _parent = value ?? ''),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _priority,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.l('優先度', 'Priority'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 0,
                            child: Text(context.l('なし', 'None')),
                          ),
                          DropdownMenuItem(
                            value: 1,
                            child: Text(context.l('中', 'Medium')),
                          ),
                          DropdownMenuItem(
                            value: 2,
                            child: Text(context.l('高', 'High')),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _priority = value ?? 0),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _estimate,
                        decoration: InputDecoration(
                          labelText: context.l('見積（分）', 'Estimate (min)'),
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(4),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _repeat,
                  decoration: InputDecoration(
                    labelText: context.l('繰り返し', 'Repeat'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(context.l('なし', 'None')),
                    ),
                    DropdownMenuItem(
                      value: 'daily',
                      child: Text(context.l('毎日', 'Daily')),
                    ),
                    DropdownMenuItem(
                      value: 'weekly',
                      child: Text(context.l('毎週', 'Weekly')),
                    ),
                    DropdownMenuItem(
                      value: 'monthly',
                      child: Text(context.l('30 日ごと', 'Every 30 days')),
                    ),
                  ],
                  onChanged: (value) => setState(() => _repeat = value ?? ''),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _tags,
                  maxLength: 200,
                  decoration: InputDecoration(
                    labelText: context.l(
                      'タグ（カンマ区切り）',
                      'Tags (comma-separated)',
                    ),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _details,
                  maxLength: 4096,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: context.l('メモ', 'Notes'),
                    counterText: '',
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (original != null && !widget.workspace.demo)
                    GoogleRecordButton(widget.workspace, original),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.l('キャンセル', 'Cancel')),
                  ),
                  if (original?.flag('readOnly') != true)
                    FilledButton(
                      onPressed: _save,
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

Future<void> startTaskFocus(
  BuildContext context,
  Workspace workspace,
  FocusController focus,
  Record task,
) async {
  if (focus.active) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l('すでにタイマーが動作しています', 'A timer is already active'),
        ),
      ),
    );
    return;
  }
  final preferences = workspace.preferences;
  await focus.command('start', {
    'mode': FocusMode.pomodoro.name,
    'taskId': task.id,
    'projectId': task.data['projectId'],
    'work': preferences.number('work', 25) * 60,
    'short': preferences.number('short', 5) * 60,
    'long': preferences.number('long', 15) * 60,
    'rounds': preferences.number('rounds', 4),
    'autoBreak': preferences.flag('autoBreak'),
    'autoWork': preferences.flag('autoWork'),
  });
}

class TaskRow extends ConsumerWidget {
  const TaskRow(
    this.task, {
    super.key,
    this.onSelect,
    this.selected = false,
    this.multi = false,
    this.compact = false,
  });
  final Record task;
  final VoidCallback? onSelect;
  final bool selected, multi, compact;

  Future<void> _menu(
    BuildContext context,
    Workspace workspace,
    FocusController focus,
    Offset offset,
  ) async {
    final layer = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        offset & const Size(1, 1),
        Offset.zero & layer.size,
      ),
      items: [
        PopupMenuItem(value: 'edit', child: Text(context.l('編集', 'Edit'))),
        PopupMenuItem(
          value: 'focus',
          child: Text(context.l('集中を開始', 'Start focus')),
        ),
        PopupMenuItem(
          value: 'archive',
          child: Text(
            task.flag('archived')
                ? context.l('アーカイブ解除', 'Unarchive')
                : context.l('アーカイブ', 'Archive'),
          ),
        ),
        if (!task.flag('readOnly'))
          PopupMenuItem(
            value: 'delete',
            child: Text(context.l('削除', 'Delete')),
          ),
      ],
    );
    if (!context.mounted) return;
    switch (action) {
      case 'edit':
        await chooseTask(context, workspace, task: task);
      case 'focus':
        await startTaskFocus(context, workspace, focus, task);
      case 'archive':
        await workspace.save(task.change({'archived': !task.flag('archived')}));
      case 'delete':
        deleteRow(context, workspace, task);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final focus = ref.watch(focusProvider);
    final p = context.colors;
    final project = workspace.get(task.string('projectId'));
    final estimate = task.number('estimate');
    final due = task.time('due');
    final done = task.flag('done');
    final parent = workspace.get(task.string('parentId'));
    final tooltip = task.number('priority') > 1
        ? context.l('優先度 高', 'High priority')
        : context.l('優先度 中', 'Medium priority');
    final detail = [
      if (isClassroomTask(task)) ...[
        task.string('classroomCourse'),
        classroomStatus(context, task),
      ],
      if (project != null) project.title,
      if (parent != null && !compact) parent.title,
      if (estimate > 0) context.l('$estimate 分', '$estimate min'),
      if (due != null && !compact) formattedDate(context, due),
    ].join('  ·  ');
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (event) =>
          unawaited(_menu(context, workspace, focus, event.globalPosition)),
      onLongPressStart: (event) =>
          unawaited(_menu(context, workspace, focus, event.globalPosition)),
      child: ListTile(
        selected: selected && multi,
        selectedTileColor: p.selection,
        minVerticalPadding: 8,
        minLeadingWidth: 32,
        horizontalTitleGap: 6,
        contentPadding: const EdgeInsets.only(left: 8, right: 11),
        onTap: onSelect ?? () => chooseTask(context, workspace, task: task),
        leading: Checkbox(
          value: multi ? selected : done,
          semanticLabel: multi
              ? context.l('タスクを選択', 'Select task')
              : context.l('タスクの完了', 'Task completion'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
          side: BorderSide(color: p.muted.withValues(alpha: .65), width: 1.3),
          onChanged: !multi && task.flag('readOnly')
              ? null
              : (_) {
                  if (multi) {
                    onSelect?.call();
                  } else {
                    HapticFeedback.selectionClick();
                    unawaited(toggleTask(workspace, task));
                  }
                },
        ),
        title: Text(
          task.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: done ? p.muted : p.ink,
            decoration: done ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: detail.isEmpty
            ? null
            : Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
        trailing: multi
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!done && task.number('priority') > 0)
                    Tooltip(
                      message: tooltip,
                      child: Icon(
                        Icons.flag_outlined,
                        size: 16,
                        color: task.number('priority') > 1
                            ? p.danger
                            : p.warning,
                      ),
                    ),
                  if (!done)
                    IconButton(
                      tooltip: context.l('集中を開始', 'Start focus'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          startTaskFocus(context, workspace, focus, task),
                      icon: const Icon(
                        Icons.play_circle_outline_rounded,
                        size: 20,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

List<Record> orderedTasks(Workspace workspace, {bool archived = false}) =>
    workspace.rows(Kind.task, archived: archived)..sort(
      (a, b) =>
          (a.number('position'), a.id).compare(b.number('position'), b.id),
    );

extension on (int, String) {
  int compare(int number, String id) {
    final order = $1.compareTo(number);
    return order == 0 ? $2.compareTo(id) : order;
  }
}

class TasksBody extends ConsumerStatefulWidget {
  const TasksBody({
    super.key,
    this.inbox = false,
    this.project,
    this.query = '',
    this.selectTask,
  });
  final bool inbox;
  final Record? project;
  final String query;
  final ValueChanged<Record>? selectTask;
  @override
  ConsumerState<TasksBody> createState() => _TasksBodyState();
}

class _TasksBodyState extends ConsumerState<TasksBody> {
  String filter = 'open';
  bool selecting = false;
  final selected = <String>{};

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider);
    final query = widget.query.trim().toLowerCase();
    final tasks = orderedTasks(workspace, archived: filter == 'archived')
        .where(
          (row) =>
              (!widget.inbox ||
                  (row.string('date').isEmpty &&
                      row.string('projectId').isEmpty)) &&
              (widget.project == null ||
                  row.string('projectId') == widget.project!.id) &&
              (query.isEmpty ||
                  '${row.title} ${row.string('details')} ${row.strings('tags').join(' ')}'
                      .toLowerCase()
                      .contains(query)) &&
              switch (filter) {
                'open' => !row.flag('done'),
                'completed' => row.flag('done'),
                'archived' => row.flag('archived'),
                _ => true,
              },
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final entry in {
              'open': context.l('未完了', 'Open'),
              'completed': context.l('完了', 'Completed'),
              'all': context.l('すべて', 'All'),
              'archived': context.l('アーカイブ', 'Archived'),
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: filter == entry.key,
                onSelected: (_) => setState(() {
                  filter = entry.key;
                  selected.clear();
                }),
              ),
            IconButton(
              tooltip: context.l('複数選択', 'Select multiple'),
              icon: Icon(selecting ? Icons.close : Icons.checklist_rounded),
              onPressed: () => setState(() {
                selecting = !selecting;
                selected.clear();
              }),
            ),
            if (!widget.inbox && widget.project == null)
              OutlinedButton.icon(
                onPressed: () => showClassroomImport(context, workspace),
                icon: const Icon(Icons.playlist_add),
                label: Text(
                  context.l('Classroom から取り込む', 'Import from Classroom'),
                ),
              ),
            if (selected.isNotEmpty)
              IconButton(
                tooltip: context.l('選択したタスクをアーカイブ', 'Archive selected tasks'),
                icon: const Icon(Icons.archive_outlined),
                onPressed: () {
                  for (final item in tasks.where(
                    (task) => selected.contains(task.id),
                  )) {
                    unawaited(
                      workspace.save(
                        item.change({'archived': filter != 'archived'}),
                      ),
                    );
                  }
                  setState(selected.clear);
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (tasks.isEmpty)
          Group(child: EmptyState(context.l('対象のタスクはありません', 'No tasks here')))
        else
          Group(
            child: ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: tasks.length,
              onReorderItem: (old, next) {
                if (selecting) return;
                final changed = tasks.removeAt(old);
                tasks.insert(next, changed);
                for (var index = 0; index < tasks.length; index++) {
                  if (tasks[index].number('position') != index) {
                    unawaited(
                      workspace.save(tasks[index].change({'position': index})),
                    );
                  }
                }
              },
              itemBuilder: (context, index) {
                final row = tasks[index];
                return Column(
                  key: ValueKey(row.id),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TaskRow(
                            row,
                            multi: selecting,
                            selected: selected.contains(row.id),
                            onSelect: selecting
                                ? () => setState(() {
                                    if (!selected.add(row.id)) {
                                      selected.remove(row.id);
                                    }
                                  })
                                : widget.selectTask == null
                                ? null
                                : () => widget.selectTask!(row),
                          ),
                        ),
                        if (!selecting && tasks.length > 1)
                          ReorderableDragStartListener(
                            index: index,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Icon(
                                Icons.drag_indicator_rounded,
                                size: 17,
                                color: context.colors.muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (index != tasks.length - 1)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}
