import 'package:daymark/app/navigation.dart';
import 'package:daymark/core/modules.dart';
import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/features/today/today.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('layout follows width and the phone bar can pin Study', () {
    expect(workspaceLayout(390, android: true), WorkspaceLayout.phone);
    expect(workspaceLayout(740, android: true), WorkspaceLayout.rail);
    expect(workspaceLayout(940, android: true), WorkspaceLayout.sidebar);
    expect(workspaceLayout(1200, android: true), WorkspaceLayout.contextual);
    const prefs = Record(preferencesId, Kind.preference, {
      'phoneNavigation': ['study', 'focus', 'notes', 'tasks'],
      'navigationOrder': ['notes', 'study', 'tasks'],
      'disabledModules': ['focus'],
    });
    expect(phonePages(prefs), [
      WorkspacePage.today,
      WorkspacePage.notes,
      WorkspacePage.study,
      WorkspacePage.tasks,
      WorkspacePage.more,
    ]);
  });

  test(
    'module settings hide navigation without deleting profile records',
    () async {
      final note = Record.create(Kind.note, {'title': 'Keep this'});
      final workspace = Workspace.demo([note]);
      addTearDown(workspace.dispose);
      await workspace.save(workspace.modules.setEnabled(ModuleId.notes, false));
      expect(workspace.modules.enabled(ModuleId.notes), isFalse);
      expect(pageEnabled(workspace.preferences, WorkspacePage.notes), isFalse);
      expect(workspace.get(note.id)?.title, 'Keep this');
      await workspace.save(workspace.modules.setEnabled(ModuleId.notes, true));
      expect(pageEnabled(workspace.preferences, WorkspacePage.notes), isTrue);
      expect(workspace.get(note.id)?.title, 'Keep this');
      expect(
        workspace.modules.setEnabled(ModuleId.core, false),
        same(workspace.preferences),
      );
    },
  );

  test('saved page order keeps known entries and appends enabled defaults', () {
    const prefs = Record(preferencesId, Kind.preference, {
      'disabledModules': ['focus', 'core'],
      'navigationHidden': ['notes'],
      'navigationOrder': ['unknown', 'study', 'study', 'tasks', 'focus'],
    });
    final order = orderedPages(prefs, defaultDesktopPages).toList();
    expect(order.take(2), [WorkspacePage.study, WorkspacePage.tasks]);
    expect(order, isNot(contains(WorkspacePage.focus)));
    expect(order, contains(WorkspacePage.today));
    expect(visibleInNavigation(prefs, WorkspacePage.notes), isFalse);
    expect(pageEnabled(prefs, WorkspacePage.notes), isTrue);
  });

  test('Today preserves legacy order and can move study and focus', () {
    const legacy = Record(preferencesId, Kind.preference, {
      'todayOrder': ['habits', 'tasks', 'focus'],
    });
    expect(orderedTodaySections(legacy).take(4), [
      'study',
      'focus',
      'habits',
      'tasks',
    ]);
    final changed = legacy.change({
      'todayOrder': ['tasks', 'study', 'focus'],
    });
    expect(orderedTodaySections(changed).take(3), ['tasks', 'study', 'focus']);
  });
}
