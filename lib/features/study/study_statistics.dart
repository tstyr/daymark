import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../design_system/components.dart';
import '../focus/focus.dart';
import 'study_data.dart';

class StudyStatistics extends StatelessWidget {
  const StudyStatistics(this.library, this.focus, {super.key});
  final StudyLibrary library;
  final FocusController focus;

  @override
  Widget build(BuildContext context) {
    if (library.decks.isEmpty && library.reviews.isEmpty) {
      return const SizedBox.shrink();
    }
    final now = DateTime.now();
    final today = dayKey(now);
    final byDay = <String, Set<String>>{};
    final bySubject = <String, Set<String>>{};
    final focusIds = <String>{};
    var standaloneSeconds = 0, total = 0, correct = 0;
    final weak = <String, int>{};
    final pending = <String>{};
    final due = <String>{};
    final reviewed = <String>{};
    for (final deck in library.decks.where((deck) => !deck.flag('archived'))) {
      for (final card in library.cardsOf(deck).where(library.available)) {
        pending.add(card.id);
        final progress = library.progress(card);
        if (progress.due case final DateTime at when !at.isAfter(now)) {
          due.add(card.id);
        }
        if (progress.difficult) {
          final unit = deck.string('unit').isNotEmpty
              ? deck.string('unit')
              : deck.title;
          weak[unit] = (weak[unit] ?? 0) + 1;
        }
      }
    }
    for (final row in library.reviews) {
      final at = row.time('at');
      if (at == null) continue;
      final day = dayKey(at);
      final card = row.string('studyCardId');
      if (day == today) {
        if (row.flag('scheduled')) reviewed.add(card);
        standaloneSeconds += row.number('seconds');
        if (row.string('focusSessionId').isNotEmpty) {
          focusIds.add(row.string('focusSessionId'));
        }
      }
      byDay.putIfAbsent(day, () => {}).add(card);
      final subject =
          library.workspace.get(row.string('studyDeckId'))?.string('subject') ??
          '';
      if (subject.isNotEmpty) {
        bySubject.putIfAbsent(subject, () => {}).add(card);
      }
      total++;
      if (row.flag('correct')) correct++;
    }
    final mastery = pending.where((id) {
      final card = library.workspace.get(id);
      return card != null && library.progress(card).mastered;
    }).length;
    final reviewCompletion = due.union(reviewed).length;
    final focusSeconds = focus.entries
        .where(
          (entry) =>
              focusIds.contains(entry['session_id']) &&
              entry['phase'] == 'work' &&
              dayKey(
                    DateTime.tryParse(
                          entry['ended_at']?.toString() ?? '',
                        )?.toLocal() ??
                        shiftDay(now, -1),
                  ) ==
                  today,
        )
        .fold(
          0,
          (sum, entry) =>
              sum +
              ((entry['seconds'] ?? entry['elapsed_seconds']) as num? ?? 0)
                  .toInt(),
        );
    String ratio(int numerator, int denominator) =>
        denominator == 0 ? '—' : '${(numerator / denominator * 100).round()}%';
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(context.l('暗記学習', 'Study')),
          Group(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  children: [
                    Text(
                      context.l(
                        '今日 ${byDay[today]?.length ?? 0} 枚',
                        '${byDay[today]?.length ?? 0} cards today',
                      ),
                    ),
                    Text(
                      context.l(
                        '学習時間 ${(standaloneSeconds + focusSeconds) ~/ 60} 分',
                        '${(standaloneSeconds + focusSeconds) ~/ 60} min studied',
                      ),
                    ),
                    Text(
                      context.l(
                        '正答率 ${ratio(correct, total)}',
                        'Accuracy ${ratio(correct, total)}',
                      ),
                    ),
                    Text(
                      context.l(
                        '習得率 ${ratio(mastery, pending.length)}',
                        'Mastery ${ratio(mastery, pending.length)}',
                      ),
                    ),
                    Text(
                      context.l(
                        '復習達成率 ${ratio(reviewed.length, reviewCompletion)}',
                        'Review completion ${ratio(reviewed.length, reviewCompletion)}',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (var offset = 27; offset >= 0; offset--)
                      Builder(
                        builder: (context) {
                          final day = dayKey(shiftDay(now, -offset));
                          final amount = byDay[day]?.length ?? 0;
                          final info = context.l(
                            '$day · $amount 枚',
                            '$day · $amount cards',
                          );
                          return Tooltip(
                            message: info,
                            child: Semantics(
                              label: info,
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(3),
                                  color: amount == 0
                                      ? context.colors.line
                                      : context.colors.accent.withValues(
                                          alpha: (amount / 20).clamp(.25, 1),
                                        ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
                if (bySubject.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  for (final entry in bySubject.entries)
                    Text(
                      context.l(
                        '${entry.key} · ${entry.value.length} 枚',
                        '${entry.key} · ${entry.value.length} cards',
                      ),
                    ),
                ],
                if (weak.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(context.l('苦手単元', 'Weak units')),
                  for (final entry in weak.entries)
                    Text(
                      context.l(
                        '${entry.key} · ${entry.value} 枚',
                        '${entry.key} · ${entry.value} cards',
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
