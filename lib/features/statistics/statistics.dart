import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../focus/focus.dart';
import '../planning/planning.dart';
import '../study/study_data.dart';
import '../study/study_statistics.dart';
import '../tasks/tasks.dart';

class StatisticsBody extends ConsumerStatefulWidget {
  const StatisticsBody({super.key});
  @override
  ConsumerState<StatisticsBody> createState() => _StatisticsBodyState();
}

class _StatisticsBodyState extends ConsumerState<StatisticsBody> {
  bool taskMetric = false;
  DateTime selected = shiftDay(DateTime.now(), 0);

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider);
    final focus = ref.watch(focusProvider);
    final tasks = orderedTasks(workspace, archived: true);
    final intervals = focus.entries
        .where((row) => row['phase'] == 'work')
        .toList();
    final today = shiftDay(DateTime.now(), 0);
    final week = shiftDay(today, 1 - today.weekday);
    final month = DateTime(today.year, today.month);
    final first = shiftDay(week, -77);
    final p = context.colors;
    DateTime end(Map<String, dynamic> row) =>
        DateTime.parse(row['ended_at'] as String).toLocal();
    int focusedSince(DateTime date) => intervals
        .where((row) => !end(row).isBefore(date))
        .fold(0, (sum, row) => sum + (row['seconds'] as int));
    String minutes(int seconds) =>
        context.l('${seconds ~/ 60} 分', '${seconds ~/ 60} min');
    final daily = <String, int>{};
    if (taskMetric) {
      for (final task in tasks.where(
        (task) => task.flag('done') && task.time('completedAt') != null,
      )) {
        daily.update(
          dayKey(task.time('completedAt')!),
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    } else {
      for (final entry in intervals) {
        final seconds = entry['seconds'] as int;
        daily.update(
          dayKey(end(entry)),
          (count) => count + seconds,
          ifAbsent: () => seconds,
        );
      }
    }
    final max = daily.values.fold(1, (a, b) => a > b ? a : b);
    final selectedIntervals = intervals
        .where((row) => dayKey(end(row)) == dayKey(selected))
        .toList();
    final completedTasks = tasks
        .where((row) => row.flag('done') && row.time('completedAt') != null)
        .toList();
    final pomodoros = intervals
        .where((row) => row['mode'] == 'pomodoro' && row['completed'] == true)
        .length;
    final workByProject = <String, int>{};
    final workByTask = <String, int>{};
    final hours = List.filled(24, 0);
    for (final row in intervals) {
      final seconds = row['seconds'] as int;
      final project = workspace.get(row['project_id'] as String? ?? '');
      if (project != null) {
        workByProject.update(
          project.title,
          (value) => value + seconds,
          ifAbsent: () => seconds,
        );
      }
      final task = workspace.get(row['task_id'] as String? ?? '');
      if (task != null) {
        workByTask.update(
          task.id,
          (value) => value + seconds,
          ifAbsent: () => seconds,
        );
      }
      hours[end(row).hour] += seconds;
    }
    final bestHour = hours.indexOf(hours.reduce((a, b) => a > b ? a : b));
    var habitsDue = 0, habitsDone = 0;
    for (var date = week; !date.isAfter(today); date = shiftDay(date, 1)) {
      for (final habit
          in workspace
              .rows(Kind.habit)
              .where((habit) => habitScheduled(habit, date))) {
        habitsDue++;
        if (habitAmount(workspace, focus, habit, date) >=
            habit.number('goal', 1)) {
          habitsDone++;
        }
      }
    }
    Widget value(String title, String detail) => ListTile(
      title: Text(title),
      trailing: Text(
        detail,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
    final projects = workByProject.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final trackedTasks = workByTask.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudyStatistics(StudyLibrary(workspace), focus),
        SectionLabel(context.l('集中時間', 'Focus time')),
        Group(
          child: divided(context, [
            value(context.l('今日', 'Today'), minutes(focusedSince(today))),
            value(context.l('今週', 'This week'), minutes(focusedSince(week))),
            value(context.l('今月', 'This month'), minutes(focusedSince(month))),
            value(
              context.l('完了したタスク', 'Completed tasks'),
              '${completedTasks.length}',
            ),
            value(context.l('完了したポモドーロ', 'Completed pomodoros'), '$pomodoros'),
            value(
              context.l('今週の習慣達成率', 'Habit completion this week'),
              habitsDue == 0
                  ? '—'
                  : '${(100 * habitsDone / habitsDue).round()}%',
            ),
            if (intervals.isNotEmpty)
              value(
                context.l('集中時間の多い時間帯（終了時刻）', 'Most focus time by end hour'),
                TimeOfDay(hour: bestHour, minute: 0).format(context),
              ),
          ]),
        ),
        const SizedBox(height: 24),
        SectionLabel(context.l('活動履歴', 'Activity history')),
        Group(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(context.l('集中時間', 'Focus time')),
                    selected: !taskMetric,
                    onSelected: (_) => setState(() => taskMetric = false),
                  ),
                  ChoiceChip(
                    label: Text(context.l('タスク完了', 'Tasks completed')),
                    selected: taskMetric,
                    onSelected: (_) => setState(() => taskMetric = true),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 475 ? 12 : 7;
                  return Row(
                    children: [
                      for (var col = 12 - columns; col < 12; col++)
                        Expanded(
                          child: Column(
                            children: [
                              for (var row = 0; row < 7; row++)
                                Builder(
                                  builder: (context) {
                                    final date = shiftDay(first, col * 7 + row);
                                    final amount = daily[dayKey(date)] ?? 0;
                                    final isSelected =
                                        dayKey(date) == dayKey(selected);
                                    return Tooltip(
                                      message:
                                          '${formattedDate(context, date)} · ${taskMetric ? amount : minutes(amount)}',
                                      child: Semantics(
                                        button: true,
                                        selected: isSelected,
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            5,
                                          ),
                                          onTap: date.isAfter(today)
                                              ? null
                                              : () => setState(
                                                  () => selected = date,
                                                ),
                                          child: AnimatedContainer(
                                            duration:
                                                MediaQuery.disableAnimationsOf(
                                                  context,
                                                )
                                                ? Duration.zero
                                                : const Duration(
                                                    milliseconds: 150,
                                                  ),
                                            height: 24,
                                            margin: const EdgeInsets.all(2),
                                            decoration: BoxDecoration(
                                              color: amount == 0
                                                  ? p.canvas
                                                  : Color.alphaBlend(
                                                      p.accent.withValues(
                                                        alpha:
                                                            .24 +
                                                            .76 * amount / max,
                                                      ),
                                                      p.surface,
                                                    ),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              border: isSelected
                                                  ? Border.all(color: p.accent)
                                                  : null,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 15),
              Text(
                formattedDate(context, selected),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (taskMetric)
                for (final task in completedTasks.where(
                  (row) => dayKey(row.time('completedAt')!) == dayKey(selected),
                ))
                  Text(task.title)
              else
                for (final row in selectedIntervals)
                  Text(
                    '${workspace.get(row['task_id'] as String? ?? '')?.title ?? context.l('集中', 'Focus')} · ${minutes(row['seconds'] as int)}',
                  ),
              if ((daily[dayKey(selected)] ?? 0) == 0)
                Text(
                  context.l('この日の記録はありません', 'No activity on this day'),
                  style: TextStyle(color: p.muted),
                ),
            ],
          ),
        ),
        if (projects.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionLabel(context.l('プロジェクト別', 'By project')),
          Group(
            child: divided(context, [
              for (final item in projects) value(item.key, minutes(item.value)),
            ]),
          ),
        ],
        if (trackedTasks.isNotEmpty) ...[
          const SizedBox(height: 24),
          SectionLabel(
            context.l('タスク別の実績と見積', 'Tracked and estimated time by task'),
          ),
          Group(
            child: divided(context, [
              for (final item in trackedTasks)
                value(
                  workspace.get(item.key)?.title ?? '',
                  '${minutes(item.value)} / ${minutes((workspace.get(item.key)?.number('estimate') ?? 0) * 60)}',
                ),
            ]),
          ),
        ],
      ],
    );
  }
}
