import 'dart:io';

import 'package:daymark/app/app.dart';
import 'package:daymark/core/plugin_manifest.dart';
import 'package:daymark/core/plugins.dart';
import 'package:daymark/core/record.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'a granted home widget is removed in safe mode',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final manifest = PluginManifest.parse(
        File('docs/examples/modular-workspace-plugin.json').readAsStringSync(),
      );
      final installed = PluginCatalog(
        const Record(preferencesId, Kind.preference, {'language': 'en'}),
        platform: 'windows',
      ).install(manifest);
      final enabled = PluginCatalog(
        installed,
        platform: 'windows',
      ).configure(manifest.id, enabled: true, grants: manifest.permissions);
      await tester.pumpWidget(DaymarkApp(samples: (_) => [enabled]));
      await tester.pumpAndSettle();
      expect(find.text('Open tasks'), findsOneWidget);

      await tester.tap(find.text('More').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Extensions').last);
      await tester.tap(find.text('Extensions').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Safe mode'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Today').first);
      await tester.pumpAndSettle();
      expect(find.text('Open tasks'), findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
}
