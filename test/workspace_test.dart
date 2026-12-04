import 'package:daymark/app/app.dart';
import 'package:daymark/app/demo.dart';
import 'package:daymark/core/auth.dart';
import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/features/focus/focus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Android callbacks require the registered endpoint and a single code',
    () {
      bool allowed(String value) => androidAuthCallback(Uri.parse(value));
      expect(allowed('dev.daymark.app://auth/callback?code=mock-code'), isTrue);
      expect(
        allowed('dev.daymark.app://other/callback?code=mock-code'),
        isFalse,
      );
      expect(
        allowed('dev.daymark.app://auth/callback?code=one&code=two'),
        isFalse,
      );
      expect(
        allowed('dev.daymark.app://auth/callback?code=one#alternate'),
        isFalse,
      );
    },
  );

  test('Browser callbacks accept one PKCE code from the same origin', () {
    final page = Uri.parse('https://daymark.hakaa.dev/auth/callback');
    bool allowed(String value) => webAuthCallback(Uri.parse(value), page);
    expect(allowed('https://daymark.hakaa.dev/auth/callback?code=one'), isTrue);
    expect(
      allowed('https://daymark.hakaa.dev/auth/callback?code=one#'),
      isTrue,
    );
    expect(allowed('https://other.example/auth/callback?code=one'), isFalse);
    expect(allowed('https://daymark.hakaa.dev/?code=one'), isFalse);
    expect(allowed('https://daymark.hakaa.dev/auth/callback?code='), isFalse);
    expect(
      allowed('https://daymark.hakaa.dev/auth/callback?code=one&code=two'),
      isFalse,
    );
    expect(
      allowed('https://daymark.hakaa.dev/auth/callback?code=one#x'),
      isFalse,
    );
  });

  test(
    'Japanese quick-add keeps planned date, deadline and estimate separate',
    () {
      final actual = QuickTask.parse('明日19時 英単語30分', DateTime(2026, 12, 2, 10));
      expect(actual.title, '英単語');
      expect(actual.day, '2026-12-03');
      expect(actual.time, DateTime(2026, 12, 3, 19));
      expect(actual.minutes, 30);
      expect(
        QuickTask.parse(
          'tomorrow 19:99 study 45 min',
          DateTime(2026, 12, 2),
        ).time,
        isNull,
      );
    },
  );

  test('soft deletion and undo preserve identity', () async {
    final workspace = Workspace.demo(const []);
    final row = Record.create(Kind.note, {'title': 'Synthetic', 'body': 'A'});
    await workspace.save(row);
    await workspace.save(row.change({}, deleted: true));
    expect(workspace.rows(Kind.note), isEmpty);
    await workspace.save(row);
    expect(workspace.rows(Kind.note).single.id, row.id);
    expect(workspace.rows(Kind.note).single.version, 3);
    workspace.dispose();
  });

  test('stopwatch pauses independently and recording is idempotent', () async {
    final timer = FocusController(null, 'synthetic');
    await timer.start();
    await timer.command('start', {'mode': 'stopwatch'});
    expect(timer.active, isTrue);
    await timer.command('pause');
    expect(timer.timer?.paused, isTrue);
    await timer.command('resume');
    expect(timer.timer?.running, isTrue);
    await timer.command('lap');
    expect(timer.timer?.laps, isNotEmpty);
    await timer.command('end');
    final original = timer.entries.length;
    await timer.command('end');
    expect(timer.entries.length, original);
    expect(timer.active, isFalse);
    timer.dispose();
  });

  testWidgets('regular entry requires configured sign-in', (tester) async {
    await tester.pumpWidget(const DaymarkApp());
    await tester.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
  });

  testWidgets('demo opens Today, adds a task and navigates with shortcuts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(DaymarkApp(samples: demoRecords));
    await tester.pumpAndSettle();
    expect(find.text('今日のタスク'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('タスク名'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '検証用タスク');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('検証用タスク'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('compact layout opens focus controls without overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(DaymarkApp(samples: demoRecords));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, '集中'));
    await tester.pumpAndSettle();
    expect(find.text('25:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('Classroom deadline opens the imported task and its submission', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final task = Record.create(Kind.task, {
      'title': 'ワークシート',
      'readOnly': true,
      'classroomCourse': '数学',
      'classroomStatus': 'TURNED_IN',
      'classroomMaterials': [
        {'title': '問題.pdf', 'url': 'https://drive.google.com/open?id=example'},
      ],
      'due': DateTime.now().toUtc().toIso8601String(),
      'done': true,
    });
    await tester.pumpWidget(DaymarkApp(samples: (_) => [task]));
    await tester.pumpAndSettle();
    await tester.tap(find.text('カレンダー').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('日').first);
    await tester.pumpAndSettle();
    expect(find.text('ワークシート'), findsOneWidget);
    await tester.tap(find.text('ワークシート'));
    await tester.pumpAndSettle();
    expect(find.text('提出済み'), findsOneWidget);
    expect(find.text('問題.pdf'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('an assignment pasted into Tasks appears on its calendar day', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(DaymarkApp(samples: (_) => []));
    await tester.pumpAndSettle();

    await tester.tap(find.text('タスク').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Classroom から取り込む'));
    await tester.pumpAndSettle();
    final day = dayKey(DateTime.now());
    await tester.enterText(
      find.byType(TextField),
      '$day 17:00 自習課題 https://classroom.google.com/c/course/a/work/details',
    );
    await tester.pump();
    await tester.tap(find.text('確認する'));
    await tester.pumpAndSettle();
    expect(find.text('自習課題'), findsOneWidget);
    await tester.tap(find.text('取り込む'));
    await tester.pumpAndSettle();
    expect(find.text('自習課題'), findsOneWidget);

    await tester.tap(find.text('カレンダー').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('日').first);
    await tester.pumpAndSettle();
    expect(find.text('自習課題'), findsOneWidget);
    await tester.tap(find.text('自習課題'));
    await tester.pumpAndSettle();
    expect(find.text('Classroom で開く'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
