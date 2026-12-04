import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../settings/classroom_assignment.dart';
import '../settings/google_record.dart';
import '../tasks/tasks.dart';

DateTime? eventDate(Record event, String field) {
  if (!event.flag('allDay')) return event.time(field);
  return DateTime.tryParse(event.string(field).split('T').first);
}

Iterable<Record> classroomDeadlines(Iterable<Record> tasks) sync* {
  for (final task in tasks) {
    if (!isClassroomTask(task) && !task.flag('showClassroomDeadline')) continue;
    final timed = task.time('due');
    final date = timed ?? task.time('date');
    if (date == null) continue;
    yield Record(task.id, Kind.event, {
      'title': task.title,
      'details': task.string('details'),
      'calendarName': 'Google Classroom',
      'classroomTaskId': task.id,
      'readOnly': true,
      'allDay': timed == null,
      'start': timed == null ? dayKey(date) : timed.toUtc().toIso8601String(),
      'end': timed == null
          ? dayKey(shiftDay(date, 1))
          : timed
                .add(const Duration(milliseconds: 1))
                .toUtc()
                .toIso8601String(),
    });
  }
}

List<Record> eventsFor(Iterable<Record> source, DateTime day) {
  final start = shiftDay(day, 0);
  final end = shiftDay(day, 1);
  final matches = <Record>[];
  for (final row in source) {
    final begin = eventDate(row, 'start');
    final finish = eventDate(row, 'end');
    if (begin == null || finish == null) continue;
    if (begin.isBefore(end) && finish.isAfter(start)) {
      matches.add(row);
    } else if (begin.isBefore(end) &&
        row.string('repeat').isNotEmpty &&
        !row.flag('externalInstance')) {
      final diff = DateTime.utc(
        start.year,
        start.month,
        start.day,
      ).difference(DateTime.utc(begin.year, begin.month, begin.day)).inDays;
      if (diff > 0 &&
          (row.string('repeat') == 'daily' ||
              (row.string('repeat') == 'weekly' && diff % 7 == 0))) {
        final projected = DateTime(
          day.year,
          day.month,
          day.day,
          begin.hour,
          begin.minute,
        );
        final projectedEnd = projected.add(finish.difference(begin));
        matches.add(
          row.change({
            'start': row.flag('allDay')
                ? dayKey(projected)
                : projected.toUtc().toIso8601String(),
            'end': row.flag('allDay')
                ? dayKey(projectedEnd)
                : projectedEnd.toUtc().toIso8601String(),
          }),
        );
      }
    }
  }
  return matches..sort(
    (a, b) => (eventDate(a, 'start') ?? start).compareTo(
      eventDate(b, 'start') ?? start,
    ),
  );
}

Future<void> editEvent(
  BuildContext context,
  Workspace workspace, {
  DateTime? date,
  Record? event,
  Record? task,
}) {
  if (event?.string('classroomTaskId').isNotEmpty == true) {
    final classroomTask = workspace.get(event!.id);
    if (classroomTask != null && !classroomTask.deleted) {
      return chooseTask(context, workspace, task: classroomTask);
    }
    return Future.value();
  }
  final record = event == null ? null : workspace.get(event.id);
  return editor<void>(
    context,
    EventEditor(
      workspace,
      date: date ?? DateTime.now(),
      original: record,
      task: task,
    ),
  );
}

Future<void> moveCalendarRecord(
  BuildContext context,
  Workspace workspace,
  Record item,
  DateTime date,
) async {
  if (item.kind == Kind.task) {
    final existing = workspace
        .rows(Kind.event)
        .where((row) => row.string('taskId') == item.id)
        .firstOrNull;
    await editEvent(
      context,
      workspace,
      date: date,
      event: existing,
      task: item,
    );
    return;
  }
  final event = workspace.get(item.id);
  if (event == null ||
      item.string('classroomTaskId').isNotEmpty ||
      event.flag('readOnly') ||
      event.string('externalId').isNotEmpty) {
    return;
  }
  final start = eventDate(event, 'start')!;
  final end = eventDate(event, 'end')!;
  final duration = end.difference(start);
  final replacement = DateTime(
    date.year,
    date.month,
    date.day,
    start.hour,
    start.minute,
  );
  final finish = replacement.add(duration);
  await workspace.save(
    event.change({
      'start': event.flag('allDay')
          ? dayKey(replacement)
          : replacement.toUtc().toIso8601String(),
      'end': event.flag('allDay')
          ? dayKey(finish)
          : finish.toUtc().toIso8601String(),
    }),
  );
}

class EventRow extends StatelessWidget {
  const EventRow(
    this.event, {
    super.key,
    required this.onOpen,
    this.compact = false,
  });
  final Record event;
  final VoidCallback onOpen;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final finish = eventDate(event, 'end');
    final start = eventDate(event, 'start');
    final classroom = event.string('classroomTaskId').isNotEmpty;
    final range = classroom
        ? [
            context.l('Classroom の締切', 'Classroom deadline'),
            if (start != null && !event.flag('allDay'))
              TimeOfDay.fromDateTime(start).format(context),
          ].join(' · ')
        : event.flag('allDay')
        ? context.l('終日', 'All day')
        : start == null
        ? ''
        : [
            TimeOfDay.fromDateTime(start).format(context),
            if (finish != null) TimeOfDay.fromDateTime(finish).format(context),
          ].join(' – ');
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 16,
          vertical: compact ? 11 : 13,
        ),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 33,
              decoration: BoxDecoration(
                color: Color(
                  event.number('color', context.colors.accent.toARGB32()),
                ),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  if (range.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      range,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.colors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (event.flag('readOnly'))
              Icon(
                classroom ? Icons.school_outlined : Icons.lock_outline_rounded,
                size: 15,
                color: context.colors.muted,
              ),
          ],
        ),
      ),
    );
  }
}

enum CalendarView { day, week, month, agenda }

class CalendarBody extends ConsumerStatefulWidget {
  const CalendarBody({super.key, this.query = ''});
  final String query;
  @override
  ConsumerState<CalendarBody> createState() => _CalendarBodyState();
}

class _CalendarBodyState extends ConsumerState<CalendarBody> {
  DateTime _day = shiftDay(DateTime.now(), 0);
  CalendarView _view = CalendarView.month;
  String _calendar = '';

  String _label(BuildContext context, CalendarView view) => switch (view) {
    CalendarView.day => context.l('日', 'Day'),
    CalendarView.week => context.l('週', 'Week'),
    CalendarView.month => context.l('月', 'Month'),
    CalendarView.agenda => context.l('予定一覧', 'Agenda'),
  };

  void _step(int delta) => setState(() {
    _day = _view == CalendarView.month
        ? DateTime(_day.year, _day.month + delta, 1)
        : shiftDay(_day, delta * (_view == CalendarView.day ? 1 : 7));
  });

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider);
    final all = [
      ...workspace.rows(Kind.event),
      ...classroomDeadlines(workspace.rows(Kind.task, archived: true)),
    ];
    final calendars = all
        .map((event) => event.string('calendarName'))
        .where((name) => name.isNotEmpty)
        .toSet();
    final query = widget.query.toLowerCase();
    final activeCalendar = calendars.contains(_calendar) ? _calendar : '';
    final events = all
        .where(
          (event) =>
              (activeCalendar.isEmpty ||
                  event.string('calendarName') == activeCalendar) &&
              '${event.title} ${event.string('details')}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
    final monthStart = DateTime(_day.year, _day.month);
    final first = workspace.preferences.flag('sundayFirst')
        ? DateTime.sunday
        : DateTime.monday;
    final gridStart = shiftDay(
      monthStart,
      -((monthStart.weekday - first + 7) % 7),
    );
    final weekStart = shiftDay(_day, -((_day.weekday - first + 7) % 7));
    final locale = Localizations.localeOf(context).toLanguageTag();
    final shown = switch (_view) {
      CalendarView.day || CalendarView.month => [_day],
      CalendarView.week => List.generate(7, (day) => shiftDay(weekStart, day)),
      CalendarView.agenda => List.generate(14, (day) => shiftDay(_day, day)),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 7,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: context.l('前へ', 'Previous'),
              onPressed: () => _step(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Text(
              _view == CalendarView.month
                  ? DateFormat.yMMMM(locale).format(_day)
                  : DateFormat.MMMd(locale).format(_day),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
            ),
            IconButton(
              tooltip: context.l('次へ', 'Next'),
              onPressed: () => _step(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            OutlinedButton(
              onPressed: () =>
                  setState(() => _day = shiftDay(DateTime.now(), 0)),
              child: Text(context.l('今日', 'Today')),
            ),
            if (calendars.isNotEmpty)
              DropdownButton<String>(
                value: activeCalendar,
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(context.l('すべてのカレンダー', 'All calendars')),
                  ),
                  for (final name in calendars)
                    DropdownMenuItem(
                      value: name,
                      child: Text(name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (value) => setState(() => _calendar = value ?? ''),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final view in CalendarView.values)
              ChoiceChip(
                label: Text(_label(context, view)),
                selected: _view == view,
                onSelected: (_) => setState(() => _view = view),
              ),
            IconButton(
              tooltip: context.l('予定を追加', 'Add event'),
              icon: const Icon(Icons.add_rounded),
              onPressed: () => editEvent(context, workspace, date: _day),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_view == CalendarView.month) ...[
          Group(
            padding: const EdgeInsets.all(10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 540;
                return Column(
                  children: [
                    Row(
                      children: [
                        for (var column = 0; column < 7; column++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                DateFormat.E(
                                  locale,
                                ).format(shiftDay(gridStart, column)),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: context.colors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    for (var row = 0; row < 6; row++)
                      Row(
                        children: [
                          for (var column = 0; column < 7; column++)
                            Expanded(
                              child: _DayCell(
                                date: shiftDay(gridStart, row * 7 + column),
                                selection: _day,
                                wide: wide,
                                events: events,
                                select: (value) => setState(() => _day = value),
                                workspace: workspace,
                              ),
                            ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 20),
        ],
        for (final day in shown)
          if (_view != CalendarView.agenda ||
              eventsFor(events, day).isNotEmpty ||
              day == shown.first)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionLabel(formattedDate(context, day, full: true)),
                  DragTarget<Record>(
                    onAcceptWithDetails: (info) => unawaited(
                      moveCalendarRecord(context, workspace, info.data, day),
                    ),
                    builder: (context, candidates, _) => Group(
                      color: candidates.isEmpty
                          ? null
                          : context.colors.selection,
                      child: eventsFor(events, day).isEmpty
                          ? EmptyState(
                              context.l('予定はありません', 'No events'),
                              icon: Icons.event_available_outlined,
                            )
                          : divided(context, [
                              for (final event in eventsFor(events, day))
                                LongPressDraggable<Record>(
                                  data: event,
                                  feedback: Material(
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Text(event.title),
                                    ),
                                  ),
                                  child: EventRow(
                                    event,
                                    onOpen: () => editEvent(
                                      context,
                                      workspace,
                                      event: event,
                                    ),
                                  ),
                                ),
                            ]),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.selection,
    required this.events,
    required this.select,
    required this.workspace,
    required this.wide,
  });
  final DateTime date, selection;
  final bool wide;
  final List<Record> events;
  final ValueChanged<DateTime> select;
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final hasEvents = eventsFor(events, date);
    final selected = dayKey(date) == dayKey(selection);
    return DragTarget<Record>(
      onAcceptWithDetails: (info) =>
          unawaited(moveCalendarRecord(context, workspace, info.data, date)),
      builder: (context, candidates, _) => Padding(
        padding: const EdgeInsets.all(2),
        child: Material(
          color: selected || candidates.isNotEmpty
              ? context.colors.selection
              : context.colors.surface,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => select(date),
            onLongPress: () => editEvent(context, workspace, date: date),
            child: Container(
              height: wide ? 58 : 44,
              padding: EdgeInsets.all(wide ? 7 : 4),
              child: Column(
                crossAxisAlignment: wide
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                      color: selected || dayKey(DateTime.now()) == dayKey(date)
                          ? context.colors.accent
                          : date.month == selection.month
                          ? context.colors.ink
                          : context.colors.muted,
                    ),
                  ),
                  if (hasEvents.isNotEmpty)
                    if (wide)
                      Text(
                        hasEvents.first.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: context.colors.accent,
                        ),
                      )
                    else
                      Icon(Icons.circle, size: 5, color: context.colors.accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EventEditor extends StatefulWidget {
  const EventEditor(
    this.workspace, {
    super.key,
    required this.date,
    this.original,
    this.task,
  });
  final Workspace workspace;
  final DateTime date;
  final Record? original, task;
  @override
  State<EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<EventEditor> {
  late final TextEditingController title, details;
  late DateTime start, end;
  late bool allDay;
  late String repeat;
  bool error = false;
  final form = GlobalKey<FormState>();
  bool get external =>
      widget.original?.string('externalId').isNotEmpty ?? false;
  bool get readOnly => widget.original?.flag('readOnly') ?? false;

  @override
  void initState() {
    super.initState();
    final original = widget.original;
    final date = widget.date;
    title = TextEditingController(text: original?.title ?? widget.task?.title);
    details = TextEditingController(text: original?.string('details'));
    start =
        (original == null ? null : eventDate(original, 'start')) ??
        DateTime(date.year, date.month, date.day, 9);
    end =
        (original == null ? null : eventDate(original, 'end')) ??
        start.add(
          Duration(
            minutes: (widget.task?.number('estimate') ?? 0) > 0
                ? widget.task!.number('estimate')
                : 30,
          ),
        );
    allDay = original?.flag('allDay') ?? false;
    repeat = original?.string('repeat') ?? '';
  }

  Future<void> pick(bool beginning) async {
    final previous = beginning ? start : end;
    final day = await showDatePicker(
      context: context,
      initialDate: previous,
      firstDate: DateTime(1950),
      lastDate: DateTime(2150),
    );
    if (day == null || !mounted) return;
    final time = allDay
        ? const TimeOfDay(hour: 0, minute: 0)
        : await showTimePicker(
            context: context,
            initialTime: TimeOfDay.fromDateTime(previous),
          );
    if (time == null || !mounted) return;
    final chosen = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (beginning) {
        if (!end.isAfter(chosen)) end = chosen.add(end.difference(start));
        start = chosen;
      } else {
        end = chosen;
      }
      error = false;
    });
  }

  @override
  void dispose() {
    title.dispose();
    details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String label(DateTime date) =>
        '${formattedDate(context, date)}${allDay ? '' : '  ${TimeOfDay.fromDateTime(date).format(context)}'}';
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
              Text(
                widget.task != null
                    ? context.l('時間枠を設定', 'Schedule time block')
                    : widget.original == null
                    ? context.l('予定を追加', 'Add event')
                    : context.l('予定', 'Event'),
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: title,
                readOnly: readOnly,
                maxLength: 240,
                decoration: InputDecoration(
                  labelText: context.l('予定名', 'Name'),
                  counterText: '',
                ),
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : context.l('名前を入力してください', 'Enter a name'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.l('終日', 'All day')),
                value: allDay,
                onChanged: readOnly
                    ? null
                    : (value) => setState(() {
                        allDay = value;
                        if (allDay && dayKey(end) == dayKey(start)) {
                          end = shiftDay(start, 1);
                        }
                      }),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: readOnly ? null : () => pick(true),
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text(label(start)),
                  ),
                  OutlinedButton.icon(
                    onPressed: readOnly ? null : () => pick(false),
                    icon: const Icon(Icons.event_available_outlined, size: 16),
                    label: Text(label(end)),
                  ),
                ],
              ),
              if (error)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    context.l('終了を開始より後に設定してください', 'End must be after start'),
                    style: TextStyle(color: context.colors.danger),
                  ),
                ),
              const SizedBox(height: 12),
              if (!external) ...[
                DropdownButtonFormField<String>(
                  initialValue: repeat,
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
                  ],
                  onChanged: readOnly
                      ? null
                      : (value) => setState(() => repeat = value ?? ''),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: details,
                readOnly: readOnly,
                minLines: 2,
                maxLines: 3,
                maxLength: 4000,
                decoration: InputDecoration(
                  labelText: context.l('メモ', 'Notes'),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (widget.original != null && !widget.workspace.demo)
                    GoogleRecordButton(widget.workspace, widget.original!),
                  if (widget.original != null && !readOnly)
                    TextButton(
                      onPressed: () {
                        deleteRow(context, widget.workspace, widget.original!);
                        Navigator.pop(context);
                      },
                      child: Text(context.l('削除', 'Delete')),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(context.l('閉じる', 'Close')),
                  ),
                  if (!readOnly)
                    FilledButton(
                      onPressed: () {
                        if (!form.currentState!.validate()) return;
                        if (allDay
                            ? dayKey(end).compareTo(dayKey(start)) <= 0
                            : !end.isAfter(start)) {
                          setState(() => error = true);
                          return;
                        }
                        final row =
                            widget.original ?? Record.create(Kind.event, {});
                        unawaited(
                          widget.workspace.save(
                            row.change({
                              'title': title.text.trim(),
                              'details': details.text.trim(),
                              'allDay': allDay,
                              'repeat': repeat,
                              'start': allDay
                                  ? dayKey(start)
                                  : start.toUtc().toIso8601String(),
                              'end': allDay
                                  ? dayKey(end)
                                  : end.toUtc().toIso8601String(),
                              if (widget.task != null)
                                'taskId': widget.task!.id,
                              if (widget.task != null)
                                'projectId': widget.task!.data['projectId'],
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
