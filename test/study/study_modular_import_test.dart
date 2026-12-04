import 'dart:convert';

import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/features/study/planning_import.dart';
import 'package:daymark/features/study/study_data.dart';
import 'package:daymark/features/study/study_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'previews edits and can undo a reset without removing review history',
    () async {
      final deck = Record.create(Kind.studyDeck, {'title': 'Test'});
      final card = Record.create(Kind.studyCard, {
        'type': 'basic',
        'front': 'Term',
        'back': 'Previous',
        'studyDeckId': deck.id,
        'source': {'page': 2, 'number': '3'},
      });
      final review = Record.create(Kind.studyReview, {
        'studyDeckId': deck.id,
        'studyCardId': card.id,
        'rating': 'good',
        'at': '2026-12-01T00:00:00.000Z',
        'correct': true,
      });
      final workspace = Workspace.demo([deck, card, review]);
      addTearDown(workspace.dispose);
      final library = StudyLibrary(workspace);
      final plan = library.planImport(
        deck,
        [
          {
            'type': 'basic',
            'front': 'Renamed',
            'back': 'Updated',
            'source': {'page': 2, 'number': '3'},
          },
        ],
        keepDuplicates: false,
        update: true,
      );
      expect(plan.updated, 1);
      expect(plan.changedAnswers, 1);
      expect(workspace.get(card.id)?.string('back'), 'Previous');
      await library.applyImport(plan, resetAt: DateTime.utc(2026, 12, 2));
      final updated = workspace.get(card.id)!;
      expect(updated.string('back'), 'Updated');
      expect(StudyLibrary(workspace).progress(updated).reviews, 0);
      expect(workspace.rows(Kind.studyReview), hasLength(1));
      expect(await StudyLibrary(workspace).undoImport(plan), isTrue);
      expect(
        StudyLibrary(workspace).progress(workspace.get(card.id)!).reviews,
        1,
      );
    },
  );

  test(
    'combined plan preview adds supported records once and rejects invalid timestamps',
    () async {
      final source = {
        'format': 'daymark.plan',
        'version': 1,
        'examDate': '2026-12-10',
        'records': [
          {
            'type': 'submission',
            'title': 'Submit',
            'due': '2026-12-08T10:00:00+09:00',
          },
          {
            'type': 'exam',
            'title': 'Written exam',
            'start': '2026-12-10',
            'end': '2026-12-10',
            'allDay': true,
          },
        ],
        'study': {
          'format': 'daymark.study',
          'version': 1,
          'deck': {'title': 'Exam'},
          'cards': [
            {'type': 'basic', 'front': 'Question', 'back': 'Answer'},
          ],
        },
      };
      final workspace = Workspace.demo(const []);
      addTearDown(workspace.dispose);
      final plan = parsePlanningImport(jsonEncode(source))!;
      expect(workspace.rows(Kind.task), isEmpty);
      expect(
        plan.rows.map((row) => row.kind),
        containsAll(
          Kind.values.where(
            (kind) => [
              Kind.task,
              Kind.event,
              Kind.studyDeck,
              Kind.studyCard,
              Kind.studyPlan,
            ].contains(kind),
          ),
        ),
      );
      expect(await plan.save(workspace), 5);
      expect(await plan.save(workspace), 0);
      expect(parsePlanningImport('{"format":"daymark.study"}'), isNull);
      expect(
        () => parsePlanningImport(
          '{"format":"daymark.plan","version":1,"records":[{"type":"deadline","title":"Invalid","due":"2026-02-30T12:00:00Z"}]}',
        ),
        throwsFormatException,
      );
    },
  );

  test('partial matching is opt-in for written answers', () {
    final card = {'back': 'oxygen'};
    expect(judgeStudyAnswer('pure oxygen', card), isFalse);
    expect(judgeStudyAnswer('pure oxygen', card, allowPartial: true), isTrue);
    expect(
      judgeStudyAnswer('salt', {'back': 'a'}, allowPartial: true),
      isFalse,
    );
  });
}
