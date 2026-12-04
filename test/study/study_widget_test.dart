import 'package:daymark/app/app.dart';
import 'package:daymark/app/theme.dart';
import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/features/focus/focus.dart';
import 'package:daymark/features/study/study_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('choice cards are graded and cloze answers can be entered', (
    tester,
  ) async {
    final deck = Record.create(Kind.studyDeck, {'title': 'Deck'});
    final choice = Record.create(Kind.studyCard, {
      'title': 'Choose',
      'front': 'Which is sodium?',
      'back': 'Na',
      'type': 'choice',
      'choices': ['Na', 'K', 'Mg', 'H'],
      'studyDeckId': deck.id,
    });
    final cloze = Record.create(Kind.studyCard, {
      'title': 'Blank',
      'front': 'The sun rises in the ____.',
      'back': 'east',
      'type': 'cloze',
      'studyDeckId': deck.id,
    });
    final session = Record.create(Kind.studySession, {
      'title': 'Deck',
      'studyDeckId': deck.id,
      'cards': [choice.id, cloze.id],
      'cursor': 0,
      'mode': 'choice',
    });
    final workspace = Workspace.demo([deck, choice, cloze, session]);
    final focus = FocusController(null, 'demo');
    addTearDown(workspace.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: daymarkTheme(Brightness.dark, ''),
        home: StudySessionView(workspace, focus, session),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Na'));
    await tester.pumpAndSettle();
    expect(find.text('Correct'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Answer in writing for this card'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'east');
    await tester.tap(find.text('Check answer'));
    await tester.pumpAndSettle();
    expect(
      find.text('The sun rises in the east.', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(workspace.rows(Kind.studyReview), hasLength(2));
    expect(
      workspace.rows(Kind.studyReview).every((row) => row.flag('correct')),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('study deck opens, grades a card, and resumes with progress', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final deck = Record.create(Kind.studyDeck, {'title': '暗記テスト'});
    final first = Record.create(Kind.studyCard, {
      'title': 'A',
      'front': 'A',
      'back': 'One',
      'studyDeckId': deck.id,
      'position': 0,
      'type': 'basic',
    });
    final second = Record.create(Kind.studyCard, {
      'title': 'B',
      'front': 'B',
      'back': 'Two',
      'studyDeckId': deck.id,
      'position': 1,
      'type': 'basic',
    });
    await tester.pumpWidget(DaymarkApp(samples: (_) => [deck, first, second]));
    await tester.pumpAndSettle();
    await tester.tap(find.text('暗記').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('暗記テスト'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学習する'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学習を開始'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.text('答えを表示'));
    await tester.pumpAndSettle();
    expect(find.text('One', findRichText: true), findsOneWidget);
    await tester.tap(find.text('普通'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('単語帳一覧'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('学習を再開 · 暗記テスト'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('暗記テスト').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('学習タスクを作成'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '目標カード数'), '3');
    await tester.tap(find.text('作成'));
    await tester.pumpAndSettle();
    expect(find.text('1〜2 枚を入力してください'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '目標カード数'), '1');
    await tester.tap(find.text('作成'));
    await tester.pumpAndSettle();
    expect(find.text('学習タスクを作成しました'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
