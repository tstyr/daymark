import 'dart:io';
import 'dart:ui' as ui;

import 'package:daymark/app/app.dart';
import 'package:daymark/app/demo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture synthetic planner screens', (tester) async {
    final boundary = GlobalKey();
    if (Platform.isWindows) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1340, 850);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
    }

    Future<void> capture(String name) async {
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final folder = Directory('captures');
        await folder.create(recursive: true);
        final image = await render.toImage();
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await File('${folder.path}/$name.png').writeAsBytes(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      });
    }

    Future<void> shortcut(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    }

    await tester.pumpWidget(
      RepaintBoundary(key: boundary, child: const DaymarkApp()),
    );
    await capture('login');
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: DaymarkApp(key: const ValueKey('demo'), samples: demoRecords),
      ),
    );
    await capture('today');
    if (!Platform.isWindows) return;
    await shortcut(LogicalKeyboardKey.digit2);
    await capture('calendar');
    await shortcut(LogicalKeyboardKey.digit3);
    await capture('tasks');
    await shortcut(LogicalKeyboardKey.keyN);
    await capture('task-editor');
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('タスク名'), findsNothing);
    await shortcut(LogicalKeyboardKey.digit4);
    await capture('focus');
    for (final (label, file) in [
      ('習慣', 'habits'),
      ('ノート', 'notes'),
      ('統計', 'statistics'),
      ('設定', 'settings'),
    ]) {
      await tester.tap(find.text(label).first);
      await capture(file);
    }
  });
}
