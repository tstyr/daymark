import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import 'scheduling.dart';
import 'study_data.dart';

ExamSchedule studyPlanSchedule(
  StudyLibrary library,
  Record plan,
  DateTime now,
) {
  final deck = library.workspace.get(plan.string('studyDeckId'));
  final exam = plan.time('exam');
  if (deck == null || deck.deleted || exam == null) {
    return const ExamSchedule([], 0, 0);
  }
  final cards = library.cardsOf(deck).where(library.available).toList()
    ..sort((a, b) {
      final pa = library.progress(a), pb = library.progress(b);
      final priority = plan.number('weakPriority', 1);
      return (((pb.difficult ? priority : 0) - (pa.difficult ? priority : 0)) *
              1000 +
          (pa.interval - pb.interval));
    });
  final target = plan.number('target').clamp(0, cards.length);
  final considered = cards.take(target);
  final learned = considered
      .where((card) => library.progress(card).mastered)
      .length;
  final due = considered.where((card) {
    final at = library.progress(card).due;
    return at != null && !at.isAfter(exam);
  }).length;
  final desired = (target * plan.number('targetPercent', 85) + 99) ~/ 100;
  final schedule = ExamSchedule.build(
    now: now,
    exam: exam,
    target: desired,
    learned: learned.clamp(0, desired),
    due: due,
    minutes: plan.number('minutes', 25).clamp(1, 600),
  );
  final moves = (plan.data['dayMoves'] as Map?)?.cast<String, dynamic>() ?? {};
  if (moves.isEmpty) return schedule;
  return ExamSchedule(
    [
      for (final day in schedule.days)
        ExamDay(
          DateTime.tryParse(moves[dayKey(day.day)]?.toString() ?? '') ??
              day.day,
          day.newCards,
          day.reviews,
          sourceDay: day.day,
        ),
    ]..sort((a, b) => a.day.compareTo(b.day)),
    schedule.unallocated,
    schedule.requiredMinutes,
  );
}

Future<void> moveStudyPlanDay(
  Workspace workspace,
  Record item,
  DateTime date,
) async {
  final plan = workspace.get(item.string('studyPlanId'));
  final exam = plan?.time('exam');
  if (plan == null ||
      exam == null ||
      !date.isBefore(exam) ||
      date.isBefore(shiftDay(DateTime.now(), 0))) {
    return;
  }
  final moves = {
    ...((plan.data['dayMoves'] as Map?)?.cast<String, dynamic>() ?? {}),
    item.string('studyPlanSourceDay'): dayKey(date),
  };
  await workspace.save(plan.change({'dayMoves': moves}));
}

Iterable<Record> studyCalendar(StudyLibrary library, DateTime now) sync* {
  final displayed = <String>{};
  Record point(
    Record deck,
    DateTime day,
    String role, {
    int fresh = 0,
    int reviews = 0,
  }) =>
      Record(studyId('calendar:${deck.id}:$role:${dayKey(day)}'), Kind.event, {
        'title': deck.title,
        'start': dayKey(day),
        'end': dayKey(shiftDay(day, 1)),
        'allDay': true,
        'readOnly': true,
        'studyDeckId': deck.id,
        'studyCalendarRole': role,
        'studyNew': fresh,
        'studyReviews': reviews,
      });

  for (final plan in library.plans) {
    final deck = library.workspace.get(plan.string('studyDeckId'));
    if (deck == null || deck.deleted || deck.flag('archived')) continue;
    if (plan.time('exam') case final DateTime exam) {
      yield point(deck, exam, 'exam');
      displayed.add(deck.id);
    }
    for (final day in studyPlanSchedule(library, plan, now).days) {
      if (day.newCards + day.reviews > 0) {
        final projected = point(
          deck,
          day.day,
          'plan',
          fresh: day.newCards,
          reviews: day.reviews,
        );
        final source = dayKey(day.sourceDay ?? day.day);
        yield Record(studyId('${projected.id}:$source'), Kind.event, {
          ...projected.data,
          'studyPlanId': plan.id,
          'studyPlanSourceDay': source,
        });
      }
    }
  }
  for (final deck in library.decks.where((deck) => !deck.flag('archived'))) {
    if (!displayed.contains(deck.id)) {
      if (library.exam(deck) case final DateTime exam) {
        yield point(deck, exam, 'exam');
      }
    }
    final counts = <String, int>{};
    for (final card in library.cardsOf(deck).where(library.available)) {
      if (library.progress(card).due case final DateTime due) {
        final key = dayKey(due.isBefore(now) ? now : due);
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    for (final entry in counts.entries) {
      yield point(
        deck,
        DateTime.parse(entry.key),
        'review',
        reviews: entry.value,
      );
    }
  }
}

Future<void> showStudyPlan(
  BuildContext context,
  Workspace workspace,
  Record deck,
) async {
  final library = StudyLibrary(workspace);
  final previous = library.plans
      .where((p) => p.string('studyDeckId') == deck.id)
      .firstOrNull;
  final size = library.cardsOf(deck).where(library.available).length;
  final fields = [
    TextEditingController(
      text:
          previous?.string('exam') ??
          dayKey(library.exam(deck) ?? shiftDay(DateTime.now(), 7)),
    ),
    TextEditingController(text: '${previous?.number('minutes') ?? 25}'),
    TextEditingController(text: '${previous?.number('target') ?? size}'),
    TextEditingController(text: '${previous?.number('targetPercent') ?? 85}'),
    TextEditingController(text: '${previous?.number('weakPriority') ?? 2}'),
  ];
  Record? provisional = previous;
  var invalid = false;
  try {
    final saved = await editor<Record>(
      context,
      StatefulBuilder(
        builder: (context, update) {
          Record? validate() {
            final date = DateTime.tryParse(fields[0].text);
            final values = fields
                .skip(1)
                .map((field) => int.tryParse(field.text))
                .toList();
            if (date == null ||
                dayKey(date) != fields[0].text ||
                date.isBefore(shiftDay(DateTime.now(), 0)) ||
                values.contains(null) ||
                values[0]! < 1 ||
                values[0]! > 600 ||
                values[1]! < 1 ||
                values[1]! > size ||
                values[2]! < 1 ||
                values[2]! > 100 ||
                values[3]! < 0 ||
                values[3]! > 3) {
              return null;
            }
            return (previous ?? Record.create(Kind.studyPlan, {})).change({
              'title': deck.title,
              'studyDeckId': deck.id,
              'exam': dayKey(date),
              'minutes': values[0],
              'target': values[1],
              'targetPercent': values[2],
              'weakPriority': values[3],
            });
          }

          final schedule = provisional == null
              ? null
              : studyPlanSchedule(library, provisional!, DateTime.now());
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.l('試験対策', 'Exam plan'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final (index, labels) in const [
                  ('試験日（YYYY-MM-DD）', 'Exam date (YYYY-MM-DD)'),
                  ('1日の学習時間（分）', 'Minutes per day'),
                  ('対象カード数', 'Target cards'),
                  ('目標習得率（%）', 'Mastery target (%)'),
                  ('苦手の優先度（0〜3）', 'Weak-card priority (0–3)'),
                ].indexed)
                  TextField(
                    controller: fields[index],
                    keyboardType: index == 0
                        ? TextInputType.datetime
                        : TextInputType.number,
                    decoration: InputDecoration(
                      labelText: context.l(labels.$1, labels.$2),
                    ),
                  ),
                if (invalid)
                  Text(
                    context.l(
                      '試験日と目標を確認してください（対象は $size 枚まで）',
                      'Check the date and targets. Up to $size cards.',
                    ),
                  ),
                if (schedule != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    context.l(
                      '残りの学習目安 ${schedule.requiredMinutes} 分',
                      'About ${schedule.requiredMinutes} minutes of study remaining',
                    ),
                  ),
                  for (final day in schedule.days.take(14))
                    Text(
                      context.l(
                        '${dayKey(day.day)} · 新規 ${day.newCards} · 復習 ${day.reviews}',
                        '${dayKey(day.day)} · ${day.newCards} new · ${day.reviews} reviews',
                      ),
                    ),
                  if (schedule.unallocated > 0)
                    Text(
                      context.l(
                        '時間内に割り当てられない分 ${schedule.unallocated} 枚。苦手カードを優先するか、対象を絞ってください。',
                        '${schedule.unallocated} cards exceed the time budget. Prioritize weak cards or lower the target.',
                      ),
                    ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => update(() {
                        provisional = validate();
                        invalid = provisional == null;
                      }),
                      child: Text(context.l('再計算', 'Recalculate')),
                    ),
                    FilledButton(
                      onPressed: () {
                        final record = validate();
                        if (record != null) {
                          Navigator.pop(context, record);
                        } else {
                          update(() => invalid = true);
                        }
                      },
                      child: Text(context.l('計画を保存', 'Save plan')),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
    if (saved != null) await workspace.save(saved, basedOnEditorVersion: true);
  } finally {
    for (final field in fields) {
      field.dispose();
    }
  }
}
