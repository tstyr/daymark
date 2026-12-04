import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/modules.dart';
import '../../core/plugin_manifest.dart';
import '../../core/plugins.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../calendar/calendar.dart';
import '../focus/focus.dart';
import '../focus/focus_view.dart';
import '../planning/planning.dart';
import '../study/study.dart';
import '../study/study_data.dart';
import '../tasks/tasks.dart';

const todaySections = [
  'study',
  'focus',
  'tasks',
  'habits',
  'schedule',
  'deadlines',
  'overdue',
  'quickAdd',
];

const sizableTodaySections = {
  'tasks',
  'habits',
  'schedule',
  'deadlines',
  'overdue',
};

Set<String> hiddenTodaySections(Record preferences) => {
  if (!preferences.data.containsKey('todayQuickAddConfigured')) 'quickAdd',
  ...preferences.strings('todayHidden'),
};

String todaySectionName(BuildContext context, String key) => switch (key) {
  'study' => context.l('今日の復習', 'Today’s study'),
  'tasks' => context.l('今日のタスク', 'Today’s tasks'),
  'habits' => context.l('今日の習慣', 'Today’s habits'),
  'schedule' => context.l('今日の予定', 'Today’s schedule'),
  'deadlines' => context.l('直近の締切', 'Upcoming deadlines'),
  'overdue' => context.l('期限切れタスク', 'Overdue tasks'),
  'quickAdd' => context.l('クイック追加', 'Quick add'),
  _ => context.l('集中タイマー', 'Focus timer'),
};

ModuleId todaySectionModule(String key) => switch (key) {
  'study' => ModuleId.study,
  'focus' => ModuleId.focus,
  'habits' => ModuleId.habits,
  _ => ModuleId.planning,
};

Iterable<String> orderedTodaySections(Record preferences) {
  final configured = preferences.strings('todayOrder');
  final legacy = !configured.contains('study');
  return {
    if (legacy) ...const ['study', 'focus'],
    ...configured.where(todaySections.contains),
    ...todaySections,
  };
}

class TodayBody extends ConsumerWidget {
  const TodayBody({
    super.key,
    required this.focusPage,
    required this.tasksPage,
    required this.habitsPage,
    required this.calendarPage,
    required this.deadlinePage,
    required this.studyPage,
    required this.contextPane,
  });
  final VoidCallback focusPage,
      tasksPage,
      habitsPage,
      calendarPage,
      deadlinePage;
  final bool contextPane;
  final void Function(String) studyPage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final focus = ref.watch(focusProvider);
    final preferences = workspace.preferences;
    final now = DateTime.now();
    final day = dayKey(now);
    final tasks = orderedTasks(workspace);
    final today = tasks
        .where(
          (task) =>
              task.string('date') == day ||
              (task.time('due') != null && dayKey(task.time('due')!) == day),
        )
        .toList();
    final overdue = tasks
        .where(
          (task) =>
              !task.flag('done') &&
              (task.time('due')?.isBefore(now) ??
                  (task.string('date').isNotEmpty &&
                      task.string('date').compareTo(day) < 0)),
        )
        .toList();
    final habits = workspace
        .rows(Kind.habit)
        .where((habit) => habitScheduled(habit, now))
        .toList();
    final deadlines =
        workspace
            .rows(Kind.deadline)
            .where(
              (item) =>
                  !item.flag('done') && item.time('due')?.isAfter(now) == true,
            )
            .toList()
          ..sort((a, b) => a.string('due').compareTo(b.string('due')));
    final schedule = eventsFor(workspace.rows(Kind.event), now);
    final sections = orderedTodaySections(
      preferences,
    ).where((key) => workspace.modules.enabled(todaySectionModule(key)));
    final hidden = hiddenTodaySections(preferences);
    int rowsFor(String key, int count) =>
        preferences.strings('todayCompact').contains(key) ? 2 : count;
    final pluginWidgets = PluginCatalog(
      preferences,
    ).contributions(PluginCapability.homeWidget);
    final hideEmpty = preferences.flag('hideEmptyToday');
    final doneCount = today.where((task) => task.flag('done')).length;
    final habitCount = habits
        .where(
          (habit) =>
              habitAmount(workspace, focus, habit, now) >=
              habit.number('goal', 1),
        )
        .length;

    Widget action(VoidCallback callback) => TextButton(
      onPressed: callback,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        minimumSize: const Size(40, 34),
      ),
      child: Text(
        context.l('すべて表示', 'View all'),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );

    Widget section(
      String key,
      List<Widget> rows,
      VoidCallback callback, {
      int? count,
      IconData icon = Icons.inbox_outlined,
    }) => hidden.contains(key) || (hideEmpty && rows.isEmpty)
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionLabel(
                  todaySectionName(context, key),
                  count: count,
                  action: action(callback),
                ),
                Group(
                  child: rows.isEmpty
                      ? EmptyState(
                          context.l('項目はありません', 'Nothing scheduled'),
                          icon: icon,
                        )
                      : divided(context, rows),
                ),
              ],
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (today.isNotEmpty || habits.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16, left: 3),
            child: Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                if (workspace.modules.enabled(ModuleId.planning) &&
                    today.isNotEmpty &&
                    !hidden.contains('tasks'))
                  _ProgressText(
                    Icons.check_circle_outline,
                    context.l(
                      'タスク $doneCount / ${today.length}',
                      'Tasks $doneCount / ${today.length}',
                    ),
                  ),
                if (workspace.modules.enabled(ModuleId.habits) &&
                    habits.isNotEmpty &&
                    !hidden.contains('habits'))
                  _ProgressText(
                    Icons.repeat_rounded,
                    context.l(
                      '習慣 $habitCount / ${habits.length}',
                      'Habits $habitCount / ${habits.length}',
                    ),
                  ),
              ],
            ),
          ),
        for (final key in sections)
          switch (key) {
            'study'
                when !hidden.contains(key) &&
                    workspace.rows(Kind.studyDeck).isNotEmpty =>
              StudyOverview(
                StudyLibrary(workspace),
                open: studyPage,
                focus: focus,
              ),
            'focus' when !hidden.contains(key) => Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: _FocusBanner(focusPage),
            ),
            'tasks' => section(
              key,
              [
                for (final task in today.take(rowsFor(key, 7)))
                  TaskRow(task, compact: true),
              ],
              tasksPage,
              count: today.length,
            ),
            'habits' => section(
              key,
              [
                for (final habit in habits.take(rowsFor(key, 5)))
                  HabitRow(habit),
              ],
              habitsPage,
              count: habits.length,
              icon: Icons.repeat_rounded,
            ),
            'schedule' when !contextPane => section(
              key,
              [
                for (final event in schedule.take(rowsFor(key, 6)))
                  EventRow(
                    event,
                    onOpen: () => editEvent(context, workspace, event: event),
                  ),
              ],
              calendarPage,
              icon: Icons.event_available_outlined,
            ),
            'deadlines' => section(
              key,
              [
                for (final deadline in deadlines.take(rowsFor(key, 3)))
                  DeadlineRow(deadline),
              ],
              deadlinePage,
              icon: Icons.flag_outlined,
            ),
            'overdue' => section(
              key,
              [
                for (final task in overdue.take(rowsFor(key, 4)))
                  TaskRow(task, compact: true),
              ],
              tasksPage,
              count: overdue.length,
            ),
            'quickAdd' when !hidden.contains(key) => Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                onPressed: () => chooseTask(context, workspace),
                label: Text(context.l('タスクを追加', 'New task')),
              ),
            ),
            _ => const SizedBox.shrink(),
          },
        if (workspace.modules.enabled(ModuleId.planning))
          for (final (_, contribution) in pluginWidgets)
            ListTile(
              leading: const Icon(Icons.checklist),
              title: Text(contribution.title),
              trailing: Text(
                '${tasks.where((task) => !task.flag('done')).length}',
              ),
              onTap: tasksPage,
            ),
      ],
    );
  }
}

class _ProgressText extends StatelessWidget {
  const _ProgressText(this.icon, this.value);
  final IconData icon;
  final String value;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: context.colors.muted),
      const SizedBox(width: 6),
      Text(
        value,
        style: TextStyle(
          color: context.colors.muted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _FocusBanner extends ConsumerWidget {
  const _FocusBanner(this.open);
  final VoidCallback open;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = ref.watch(focusProvider);
    final prefs = ref.watch(workspaceProvider).preferences;
    final p = context.colors;
    return Group(
      color: p.selection,
      padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 14),
      child: LayoutBuilder(
        builder: (context, box) {
          final title = focus.active
              ? phaseName(context, focus.timer!.phase)
              : context.l('集中タイマー', 'Focus timer');
          final action = focus.active
              ? OutlinedButton(
                  onPressed: open,
                  child: Text(context.l('開く', 'Open')),
                )
              : FilledButton.icon(
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(context.l('開始', 'Start')),
                  onPressed: focus.busy
                      ? null
                      : () {
                          unawaited(
                            focus.command('start', {
                              'mode': 'pomodoro',
                              'work': prefs.number('work', 25) * 60,
                              'short': prefs.number('short', 5) * 60,
                              'long': prefs.number('long', 15) * 60,
                              'rounds': prefs.number('rounds', 4),
                              'autoBreak': prefs.flag('autoBreak'),
                              'autoWork': prefs.flag('autoWork'),
                            }),
                          );
                        },
                );
          final summary = Row(
            children: [
              if (box.maxWidth > 305) ...[
                Container(
                  width: 45,
                  height: 45,
                  decoration: BoxDecoration(
                    color: p.surface.withValues(alpha: .85),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(Icons.timer_outlined, size: 23, color: p.accent),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      focus.active
                          ? modeName(context, focus.timer!.mode)
                          : context.l('ポモドーロ', 'Pomodoro'),
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              TimeDisplay(
                focus,
                fallback: prefs.number('work', 25) * 60,
                size: box.maxWidth > 360 ? 29 : 23,
              ),
            ],
          );
          if (box.maxWidth < 280) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [summary, const SizedBox(height: 10), action],
            );
          }
          return Row(
            children: [
              Expanded(child: summary),
              SizedBox(width: box.maxWidth > 360 ? 22 : 12),
              action,
            ],
          );
        },
      ),
    );
  }
}

class ScheduleContext extends ConsumerWidget {
  const ScheduleContext({
    super.key,
    required this.calendarPage,
    required this.focusPage,
    this.task,
  });
  final VoidCallback calendarPage, focusPage;
  final Record? task;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final focus = ref.watch(focusProvider);
    final events = eventsFor(workspace.rows(Kind.event), DateTime.now());
    final p = context.colors;
    final now = DateTime.now();
    Record? next = events
        .where(
          (event) =>
              !event.flag('allDay') &&
              eventDate(event, 'start')?.isAfter(now) == true,
        )
        .firstOrNull;
    final showSchedule =
        workspace.modules.enabled(ModuleId.planning) &&
        !workspace.preferences.strings('todayHidden').contains('schedule');
    return ColoredBox(
      color: p.sidebar,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(17, 20, 17, 20),
        children: [
          if (workspace.modules.enabled(ModuleId.planning) && task != null) ...[
            SectionLabel(context.l('選択中のタスク', 'Selected task')),
            Group(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Draggable<Record>(
                    data: task!,
                    feedback: Material(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(task!.title),
                      ),
                    ),
                    child: Text(
                      task!.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (task!.string('details').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        task!.string('details'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () =>
                        moveCalendarRecord(context, workspace, task!, now),
                    icon: const Icon(Icons.event_available_outlined, size: 16),
                    label: Text(context.l('時間枠を設定', 'Schedule time block')),
                  ),
                  TextButton(
                    onPressed: () => chooseTask(context, workspace, task: task),
                    child: Text(context.l('タスクを編集', 'Edit task')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          if (showSchedule &&
              (!workspace.preferences.flag('hideEmptyToday') ||
                  events.isNotEmpty)) ...[
            SectionLabel(
              context.l('今日の予定', 'Today’s schedule'),
              action: IconButton(
                tooltip: context.l('カレンダーを開く', 'Open calendar'),
                onPressed: calendarPage,
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
              ),
            ),
            if (next != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10, left: 3),
                child: Text(
                  context.l(
                    '次の予定 · ${TimeOfDay.fromDateTime(eventDate(next, 'start')!).format(context)}',
                    'Up next · ${TimeOfDay.fromDateTime(eventDate(next, 'start')!).format(context)}',
                  ),
                  style: TextStyle(
                    color: p.accent,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            Group(
              child: events.isEmpty
                  ? EmptyState(
                      context.l('予定はありません', 'No events today'),
                      icon: Icons.event_available_outlined,
                    )
                  : divided(context, [
                      for (final event in events)
                        EventRow(
                          event,
                          compact: true,
                          onOpen: () =>
                              editEvent(context, workspace, event: event),
                        ),
                    ]),
            ),
            const SizedBox(height: 22),
          ],
          if (workspace.modules.enabled(ModuleId.focus)) ...[
            SectionLabel(
              context.l('集中', 'Focus'),
              action: IconButton(
                tooltip: context.l('集中画面を開く', 'Open focus'),
                onPressed: focusPage,
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
              ),
            ),
            Group(
              padding: const EdgeInsets.fromLTRB(13, 15, 13, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.timer_outlined, size: 17, color: p.accent),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          focus.active
                              ? phaseName(context, focus.timer!.phase)
                              : context.l('ポモドーロ', 'Pomodoro'),
                          style: TextStyle(
                            fontSize: 12,
                            color: p.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  TimeDisplay(
                    focus,
                    fallback: workspace.preferences.number('work', 25) * 60,
                    size: 30,
                  ),
                  if (focus.active)
                    TimerControls(focus, compact: true)
                  else
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: focusPage,
                        child: Text(context.l('タイマーを開く', 'Open timer')),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
