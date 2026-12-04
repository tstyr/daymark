import 'dart:convert';
import 'dart:math';
import 'package:uuid/uuid.dart';

import '../../core/record.dart';
import '../../core/workspace.dart';
import 'scheduling.dart';
import 'study_import.dart';

String studyId(String key) =>
    const Uuid().v5(Namespace.url.value, 'daymark-study:$key');

typedef StudyImportChange = ({Record? before, Record after});

class StudyImportPlan {
  const StudyImportPlan(this.deck, this.newDeck, this.cards);

  final Record deck;
  final bool newDeck;
  final List<StudyImportChange> cards;

  int get updated =>
      cards.where((change) => change.before?.deleted == false).length;
  int get changedAnswers => cards.where((change) {
    final before = change.before;
    return before != null &&
        !before.deleted &&
        studyFingerprint(before.data) != studyFingerprint(change.after.data);
  }).length;
}

String? _sourceKey(Map<String, dynamic> data) {
  final source = data['source'];
  if (source is! Map) return null;
  final page = source['page']?.toString().trim() ?? '';
  final number = source['number']?.toString().trim() ?? '';
  final title = source['title']?.toString().trim() ?? '';
  return page.isNotEmpty && number.isNotEmpty
      ? jsonEncode([title, page, number])
      : null;
}

class StudyLibrary {
  StudyLibrary(this.workspace) {
    for (final card in workspace.rows(Kind.studyCard, archived: true)) {
      cards.putIfAbsent(card.string('studyDeckId'), () => []).add(card);
    }
    reviews = workspace.rows(Kind.studyReview);
    for (final review in reviews) {
      _history.putIfAbsent(review.string('studyCardId'), () => []).add(review);
    }
    for (final state in workspace.rows(Kind.studyCardState)) {
      _states[state.string('studyCardId')] = state;
    }
  }

  final Workspace workspace;
  final cards = <String, List<Record>>{};
  final _history = <String, List<Record>>{};
  final _states = <String, Record>{};
  final _progress = <String, StudyProgress>{};
  late final List<Record> reviews;
  List<Record> get decks => workspace.rows(Kind.studyDeck, archived: true);
  List<Record> get plans => workspace.rows(Kind.studyPlan);
  List<Record> get sessions => workspace.rows(Kind.studySession);
  List<Record> cardsOf(Record deck) =>
      List.of(cards[deck.id] ?? [])
        ..sort((a, b) => a.number('position').compareTo(b.number('position')));

  DateTime? exam(Record deck) {
    final plan = plans
        .where((row) => row.string('studyDeckId') == deck.id)
        .firstOrNull;
    final deadline = workspace.get(deck.string('studyDeadlineId'));
    return plan?.time('exam') ??
        (deadline != null && !deadline.deleted
            ? deadline.time('due') ?? deadline.time('date')
            : null) ??
        deck.time('exam');
  }

  bool available(Record card) =>
      !card.flag('needsReview') &&
      card.string('back').trim().isNotEmpty &&
      !card.flag('archived');

  StudyProgress progress(Record card) => _progress.putIfAbsent(card.id, () {
    final state = _states[card.id];
    final deck = workspace.get(card.string('studyDeckId'));
    final oldReset = deck?.time('progressSince') ?? state?.time('resetAt');
    final cardReset = card.time('progressSince');
    return StudyProgress.replay(
      _history[card.id] ?? [],
      since:
          cardReset != null && (oldReset == null || cardReset.isAfter(oldReset))
          ? cardReset
          : oldReset,
    );
  });

  ({int due, int fresh, int difficult, int mastered}) counts(
    Record deck,
    DateTime now,
  ) {
    var due = 0, fresh = 0, difficult = 0, mastered = 0;
    for (final card in cardsOf(deck).where(available)) {
      final state = progress(card);
      if (state.due == null) {
        fresh++;
      } else if (!state.due!.isAfter(now)) {
        due++;
      }
      if (state.difficult) difficult++;
      if (state.mastered) mastered++;
    }
    return (due: due, fresh: fresh, difficult: difficult, mastered: mastered);
  }

  List<Record> queue(Record deck, String filter, DateTime now) {
    final entries = cardsOf(deck).where(available).toList();
    if (filter == 'daily') {
      final today = reviews.where(
        (row) =>
            row.string('studyDeckId') == deck.id &&
            row.time('at') != null &&
            dayKey(row.time('at')!) == dayKey(now),
      );
      final seen = today.map((row) => row.string('studyCardId')).toSet();
      final newDone = today
          .where((row) => row.flag('newCard'))
          .map((row) => row.string('studyCardId'))
          .toSet()
          .length;
      final newSlots = max(0, deck.number('dailyNew', 20) - newDone);
      final reviewSlots = max(
        0,
        deck.number('dailyReview', 100) - seen.length + newDone,
      );
      return [
        ...entries
            .where((card) {
              final due = progress(card).due;
              return due != null && !due.isAfter(now);
            })
            .take(reviewSlots),
        ...entries.where((card) => progress(card).due == null).take(newSlots),
      ];
    }
    return entries.where((card) {
      final state = progress(card);
      return switch (filter) {
        'favorite' => card.flag('favorite'),
        'difficult' => state.difficult,
        'mistakes' => (_history[card.id] ?? []).any(
          (row) => row.string('rating') == 'again',
        ),
        'lowAccuracy' =>
          state.reviews > 0 && state.correct * 4 < state.reviews * 3,
        'new' => !state.mastered,
        _ => true,
      };
    }).toList();
  }

  Future<int> importRows(
    Record deck,
    Iterable<Map<String, dynamic>> values, {
    required bool keepDuplicates,
  }) async {
    final plan = planImport(deck, values, keepDuplicates: keepDuplicates);
    await applyImport(plan);
    return plan.cards.length;
  }

  StudyImportPlan planImport(
    Record deck,
    Iterable<Map<String, dynamic>> values, {
    required bool keepDuplicates,
    bool update = false,
  }) {
    final older = cards[deck.id] ?? [];
    final matches = older.map((card) => studyFingerprint(card.data)).toSet();
    final bySource = <String, List<Record>>{};
    final byQuestion = <String, List<Record>>{};
    if (update) {
      for (final card in older) {
        final source = _sourceKey(card.data);
        if (source != null) bySource.putIfAbsent(source, () => []).add(card);
        byQuestion.putIfAbsent(card.string('front').trim(), () => []).add(card);
      }
    }
    var position = older.fold(
      0,
      (maxPosition, row) => max(maxPosition, row.number('position') + 1),
    );
    final incoming = <StudyImportChange>[];
    final used = <String>{};
    for (final value in values) {
      final fingerprint = studyFingerprint(value);
      if (update) {
        final candidates =
            bySource[_sourceKey(value)] ??
            byQuestion[(value['front'] as String).trim()] ??
            const [];
        if (candidates.length > 1) continue;
        final before = candidates.singleOrNull;
        if (before != null) {
          if (used.add(before.id)) {
            final after = before.change({
              ...value,
              'title': studyTitle(value['front'] as String),
            });
            if (jsonEncode(before.data) != jsonEncode(after.data)) {
              incoming.add((before: before, after: after));
            }
          }
          continue;
        }
      }
      if (!keepDuplicates && !matches.add(fingerprint)) continue;
      final key = keepDuplicates
          ? '${deck.id}:$position:$fingerprint'
          : '${deck.id}:$fingerprint';
      final id = studyId(key);
      final before = workspace.get(id);
      if (!used.add(id) || before?.deleted == false) continue;
      incoming.add((
        before: before,
        after: Record(id, Kind.studyCard, {
          ...value,
          'title': studyTitle(value['front'] as String),
          'studyDeckId': deck.id,
          'position': position++,
        }, version: before?.version ?? 0),
      ));
    }
    return StudyImportPlan(deck, workspace.get(deck.id) == null, incoming);
  }

  Future<void> applyImport(StudyImportPlan plan, {DateTime? resetAt}) async {
    if (plan.cards.isEmpty) return;
    if ((plan.newDeck && workspace.get(plan.deck.id) != null) ||
        plan.cards.any(
          (change) =>
              workspace.get(change.after.id)?.version != change.before?.version,
        )) {
      throw StateError('The deck changed. Preview the import again.');
    }
    await workspace.saveMany([
      if (plan.newDeck) plan.deck,
      for (final change in plan.cards)
        change.before?.deleted == false &&
                resetAt != null &&
                studyFingerprint(change.before!.data) !=
                    studyFingerprint(change.after.data)
            ? change.after.change({
                'progressSince': resetAt.toUtc().toIso8601String(),
              })
            : change.after,
    ], basedOnEditorVersion: true);
    if (workspace.local && workspace.storageError) {
      throw StateError('Could not save the study import to the device.');
    }
  }

  Future<bool> undoImport(StudyImportPlan plan) async {
    final restored = <Record>[];
    for (final change in plan.cards) {
      final current = workspace.get(change.after.id);
      if (current == null ||
          current.version != change.after.version + 1 ||
          (change.before?.deleted != false &&
              (_history[current.id]?.isNotEmpty ?? false))) {
        return false;
      }
      final before = change.before;
      restored.add(
        before == null
            ? current.change({}, deleted: true)
            : before.change({}, version: current.version),
      );
    }
    if (plan.newDeck) {
      final current = workspace.get(plan.deck.id);
      if (current == null ||
          current.version != plan.deck.version + 1 ||
          (cards[plan.deck.id]?.length ?? 0) != plan.cards.length) {
        return false;
      }
      restored.add(current.change({}, deleted: true));
    }
    await workspace.saveMany(restored, basedOnEditorVersion: true);
    return !workspace.local || !workspace.storageError;
  }

  Future<void> recordReview(
    Record session,
    Record card,
    StudyRating rating, {
    required bool? correct,
    required int seconds,
    String? focusSession,
    required bool exam,
  }) async {
    final position = session.number('cursor');
    final id = studyId('${session.id}:$position:${card.id}');
    final ids = session.strings('cards');
    if (workspace.get(id) != null) {
      await workspace.save(
        session.change({
          'cursor': position + 1,
          'finished': position + 1 >= ids.length,
        }),
      );
      return;
    }
    final now = DateTime.now();
    final at = now.toUtc().toIso8601String();
    final before = progress(card);
    final next = before.rate(rating, now, exam: exam);
    final isCorrect = correct ?? rating != StudyRating.again;
    final due = before.due;
    final review = Record(id, Kind.studyReview, {
      'title': card.title,
      'studyDeckId': session.string('studyDeckId'),
      'studyCardId': card.id,
      'studySessionId': session.id,
      'at': at,
      'rating': rating.name,
      'correct': isCorrect,
      'newCard': before.reviews == 0,
      'scheduled': due != null && !due.isAfter(now),
      'seconds': seconds.clamp(0, 600),
      'exam': exam,
      'focusSessionId': ?focusSession,
      if (session.string('taskId').isNotEmpty)
        'taskId': session.string('taskId'),
    });
    final stateId = studyId('state:${card.id}');
    final state = Record(stateId, Kind.studyCardState, {
      'title': card.title,
      'studyDeckId': card.string('studyDeckId'),
      'studyCardId': card.id,
      'nextDue': next.due!.toUtc().toIso8601String(),
      'interval': next.interval,
      'mastered': next.mastered,
    });
    final task = workspace.get(session.string('taskId'));
    final distinct = {
      card.id,
      if (task != null)
        for (final history in reviews.where(
          (entry) => entry.string('taskId') == task.id,
        ))
          history.string('studyCardId'),
    }.length;
    await workspace.saveMany([
      review,
      state,
      session.change({
        'cursor': position + 1,
        'at': at,
        'finished': position + 1 >= ids.length,
        'wrong': [...session.strings('wrong'), if (!isCorrect) card.id],
      }),
      if (task != null && !task.deleted && !task.flag('readOnly'))
        task.change({
          'studyProgress': distinct,
          if (!task.flag('done') &&
              task.number('studyGoal') > 0 &&
              distinct >= task.number('studyGoal')) ...{
            'done': true,
            'completedAt': at,
          },
        }),
    ]);
  }
}

String studyTitle(String title) =>
    String.fromCharCodes(title.trim().runes.take(220));
