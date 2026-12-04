import 'dart:convert';

import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/features/study/scheduling.dart';
import 'package:daymark/features/study/study_data.dart';
import 'package:daymark/features/study/study_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'native formats keep Unicode and hold uncertain answers out of study',
    () {
      final input = parseStudyImport(r'''
{
  "format":"daymark.study","version":1,"deck":{"title":"期末 α"},
  "cards":[
    {"type":"basic","front":"式は？\n次の行","back":"H₂O","source":{"page":12,"number":"6a"}},
    {"type":"cloze","front":"Salt contains ____.","back":"Na"},
    {"type":"basic","front":"読み取り中","back":null,"needsReview":true},
    {"type":"choice","front":"X","back":"Na","choices":["Na","Nａ","Cl","Mg"]}
  ]
}''');
      expect(input.deck['title'], '期末 α');
      expect(input.rows.first.fields['front'], '式は？\n次の行');
      expect(input.rows.first.fields['source'], {'page': 12, 'number': '6a'});
      expect(input.rows[1].fields['type'], 'cloze');
      expect(input.rows[2].fields['back'], isNull);
      expect(input.rows[3].error, isNotNull);
      expect(
        () => parseStudyImport('{"format":"daymark.study","version":2}'),
        throwsFormatException,
      );
      expect(() => parseStudyImport('{ "cards": [ }'), throwsFormatException);
    },
  );

  test('fenced JSON and delimited files preserve quoting, rows and mapping', () {
    final fence = String.fromCharCode(96) * 3;
    final fenced = parseStudyImport(
      'Text from AI\n${fence}json\n[{"question":"語","answer":"word"}]\n$fence',
    );
    expect(fenced.rows.single.fields['front'], '語');
    final csv = parseStudyImport('問題,解答,解説\r\n"a,b","he said ""yes""","a\nb"');
    expect(csv.rows.single.fields['back'], 'he said "yes"');
    expect(csv.rows.single.fields['explanation'], 'a\nb');
    final tsv = parseStudyImport(
      '訳\t用語\t説明\n軌道\torbit\t軌道上',
      columns: {'front': 1, 'back': 0, 'explanation': 2},
    );
    expect(tsv.rows[1].fields['back'], '軌道');
    expect(() => parseStudyImport('"unfinished'), throwsFormatException);
  });

  test('strict symbols remain distinct and suitable options are bounded', () {
    final card = {
      'back': 'CO',
      'acceptedAnswers': ['carbon monoxide'],
    };
    expect(judgeStudyAnswer('Co', card), isFalse);
    expect(judgeStudyAnswer('ＣＯ', card), isFalse);
    expect(judgeStudyAnswer('ＣＯ', card, ignoreWidth: true), isTrue);
    expect(judgeStudyAnswer('C O', card), isFalse);
    expect(judgeStudyAnswer('C O', card, ignoreSpace: true), isTrue);
    expect(studyChoices(card, ['carbon monoxide', 'CO', 'O₂']), isEmpty);
    expect(studyChoices(card, ['CO', 'O₂', 'H₂O', 'NaCl', 'Mg']), [
      'CO',
      'O₂',
      'H₂O',
      'NaCl',
    ]);
  });

  test(
    'imports 1000 cards and preserves idempotency and pending review flags',
    () async {
      final src = jsonEncode({
        'format': studyFormat,
        'version': studyVersion,
        'deck': {'title': '一括'},
        'cards': [
          for (var i = 0; i < 1000; i++)
            {
              'type': 'basic',
              'front': '語 $i',
              'back': i == 0 ? null : 'word $i',
              'needsReview': i == 0,
            },
        ],
      });
      final data = parseStudyImport(src);
      final ws = Workspace.demo([]);
      addTearDown(ws.dispose);
      final deck = Record.create(Kind.studyDeck, data.deck);
      expect(
        await StudyLibrary(ws).importRows(
          deck,
          data.rows.map((row) => row.fields),
          keepDuplicates: false,
        ),
        1000,
      );
      expect(
        await StudyLibrary(ws).importRows(
          deck,
          data.rows.map((row) => row.fields),
          keepDuplicates: false,
        ),
        0,
      );
      final library = StudyLibrary(ws);
      expect(library.cardsOf(deck), hasLength(1000));
      expect(library.queue(deck, 'all', DateTime.now()), hasLength(999));
      expect(library.queue(deck, 'daily', DateTime.now()), hasLength(20));
    },
  );

  test(
    'one review writes independent state and increments a linked task once',
    () async {
      final deck = Record.create(Kind.studyDeck, {'title': 'A'});
      final card = Record.create(Kind.studyCard, {
        'title': 'A',
        'front': 'A',
        'back': 'B',
        'studyDeckId': deck.id,
      });
      final task = Record.create(Kind.task, {
        'title': 'Study A',
        'studyDeckId': deck.id,
        'studyGoal': 1,
      });
      final session = Record.create(Kind.studySession, {
        'title': 'A',
        'studyDeckId': deck.id,
        'cards': [card.id],
        'taskId': task.id,
      });
      final ws = Workspace.demo([deck, card, task, session]);
      addTearDown(ws.dispose);
      await StudyLibrary(ws).recordReview(
        session,
        card,
        StudyRating.again,
        correct: false,
        seconds: 15,
        exam: false,
      );
      await StudyLibrary(ws).recordReview(
        session,
        card,
        StudyRating.good,
        correct: true,
        seconds: 15,
        exam: false,
      );
      expect(ws.rows(Kind.studyReview), hasLength(1));
      expect(ws.rows(Kind.studyCardState), hasLength(1));
      expect(ws.get(session.id)?.flag('finished'), isTrue);
      expect(ws.get(task.id)?.flag('done'), isTrue);
      expect(StudyLibrary(ws).progress(card).difficult, isTrue);
    },
  );

  test('the study overview uses a saved exam plan date', () {
    final deck = Record.create(Kind.studyDeck, {
      'title': 'A',
      'exam': '2026-12-09',
    });
    final plan = Record.create(Kind.studyPlan, {
      'title': 'A',
      'studyDeckId': deck.id,
      'exam': '2026-12-11',
    });
    final workspace = Workspace.demo([deck, plan]);
    addTearDown(workspace.dispose);
    expect(StudyLibrary(workspace).exam(deck), DateTime(2026, 12, 11));
  });

  test('deterministic review delay and local-date exam recalc', () {
    final start = DateTime.utc(2026, 12, 4, 16);
    expect(
      const StudyProgress().rate(StudyRating.again, start).due,
      start.add(const Duration(minutes: 10)),
    );
    final advanced = const StudyProgress(
      interval: 12,
    ).rate(StudyRating.good, start);
    expect(advanced.mastered, isTrue);
    expect(advanced.due, start.add(const Duration(days: 24)));
    final now = DateTime(2026, 12, 4, 23, 55), exam = DateTime(2026, 12, 8);
    final schedule = ExamSchedule.build(
      now: now,
      exam: exam,
      target: 150,
      learned: 0,
      due: 20,
      minutes: 12,
    );
    expect(schedule.days, hasLength(4));
    expect(schedule.days.first.day, DateTime(2026, 12, 4));
    expect(schedule.unallocated, greaterThan(0));
    final revised = ExamSchedule.build(
      now: now,
      exam: exam,
      target: 150,
      learned: 90,
      due: 20,
      minutes: 12,
    );
    expect(revised.unallocated, lessThan(schedule.unallocated));
  });
}
