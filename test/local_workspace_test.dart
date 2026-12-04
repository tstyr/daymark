import 'dart:io';
import 'dart:typed_data';

import 'package:daymark/core/local_database.dart';
import 'package:daymark/core/local_database_native.dart';
import 'package:daymark/core/local_workspace_storage.dart';
import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/features/focus/focus.dart';
import 'package:daymark/features/study/local_media.dart';
import 'package:daymark/features/study/study_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late String path;
  late LocalWorkspaceStorage storage;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('daymark-workspace-test-');
    path = '${folder.path}${Platform.pathSeparator}workspace.sqlite';
    storage = LocalWorkspaceStorage(SqliteLocalDatabase(path));
  });
  tearDown(() => folder.delete(recursive: true));

  Future<Workspace> open([LocalWorkspaceStorage? device]) async {
    final workspace = Workspace.local(device ?? storage);
    addTearDown(workspace.dispose);
    await workspace.start();
    return workspace;
  }

  test(
    'restores planning, 1500 imported cards, reviews and attachments',
    () async {
      final first = await open();
      final records = [
        Record.create(Kind.task, {'title': 'Biology'}),
        Record.create(Kind.note, {
          'title': 'Lab notes',
          'body': 'Measurements',
        }),
        Record.create(Kind.event, {
          'title': 'Exam',
          'start': '2026-12-18T00:30:00Z',
          'end': '2026-12-18T01:30:00Z',
        }),
        Record.create(Kind.studyPlan, {'title': 'Study plan'}),
        const Record(preferencesId, Kind.preference, {
          'theme': 'amoled',
          'pluginsSafeMode': true,
        }),
      ];
      expect(await first.addRecords(records), records.length);
      final study = StudyLibrary(first);
      final cards = [
        for (var i = 0; i < 1500; i++)
          {'front': 'Question $i', 'back': 'Answer $i'},
      ];
      final plan = study.planImport(
        Record.create(Kind.studyDeck, {'title': 'Biology'}),
        cards,
        keepDuplicates: false,
      );
      await study.applyImport(plan);
      final card = plan.cards.first.after;
      final review = Record.create(Kind.studyReview, {
        'cardId': card.id,
        'rating': 'good',
      });
      await first.save(review);
      final blob = Uint8List.fromList([41, 42, 255]);
      await StudyMediaStore.of(first).set(card.id, 'image', blob);
      await StudyMediaStore.of(
        first,
      ).set(card.id, 'audio', Uint8List.fromList(blob.reversed.toList()));

      final reopened = await open(
        LocalWorkspaceStorage(SqliteLocalDatabase(path)),
      );
      expect(reopened.mode, WorkspaceMode.local);
      expect(reopened.client, isNull);
      expect(reopened.syncStatus, WorkspaceSync.clean);
      expect(reopened.rows(Kind.studyCard).length, 1500);
      expect(reopened.get(review.id)?.string('rating'), 'good');
      for (final row in records) {
        expect(reopened.get(row.id)?.data, row.data);
      }
      expect(await StudyMediaStore.of(reopened).get(card.id, 'image'), blob);
      expect(
        await StudyMediaStore.of(reopened).get(card.id, 'audio'),
        blob.reversed,
      );
      expect(await storage.database.usage(), greaterThan(100000));
      expect((await reopened.exportRows()).length, 1507);
      final demo = Workspace.demo([]);
      addTearDown(demo.dispose);
      await demo.save(Record.create(Kind.task, {'title': 'Demo sample'}));
      expect(reopened.rows(Kind.task).single.title, 'Biology');
      expect(demo.rows(Kind.studyCard), isEmpty);
    },
  );

  test(
    'stale writers preserve full transactions, deletion clears only local data',
    () async {
      await storage.write('app/workspace', 'local');
      final first = await open();
      final original = Record.create(Kind.task, {'title': 'Original'});
      await first.save(original);
      final second = await open();
      await first.save(first.get(original.id)!.change({'title': 'First edit'}));
      final otherwiseValid = Record.create(Kind.note, {
        'title': 'No partial write',
      });
      await second.saveMany([
        second.get(original.id)!.change({'title': 'Stale edit'}),
        otherwiseValid,
      ], basedOnEditorVersion: true);
      expect(second.localConflict, isTrue);
      expect(second.unsavedLocalJson, contains('No partial write'));
      expect(second.get(original.id)?.title, 'First edit');
      expect(second.get(otherwiseValid.id), isNull);
      await first.deleteLocalData();
      await expectLater(
        storage.saveMedia(
          second.localEpoch,
          original.id,
          'image',
          Uint8List(1),
        ),
        throwsA(isA<LocalConflict>()),
      );
      await second.refreshLocal();
      expect(second.hasUnsavedLocalEdits, isFalse);
      expect(await second.exportRows(), isEmpty);
      expect(await storage.read('app/workspace'), 'local');
    },
  );

  test(
    'recovers an uncommitted transaction, applies the v1 schema, and retries a failed write',
    () async {
      final previous = sqlite3.open(path);
      previous.execute(
        'CREATE TABLE local_data(key TEXT PRIMARY KEY, value BLOB NOT NULL)',
      );
      previous.execute('INSERT INTO local_data VALUES (?, ?)', [
        'app/workspace',
        'local',
      ]);
      previous.execute('BEGIN');
      previous.execute('INSERT INTO local_data VALUES (?, ?)', [
        'app/uncommitted',
        'kept out',
      ]);
      previous.close();
      expect(await storage.read('app/workspace'), 'local');
      expect(await storage.read('app/uncommitted'), isNull);
      final upgraded = sqlite3.open(path);
      expect(upgraded.userVersion, 1);
      upgraded.close();
      final db = _BlockedWrites(storage.database);
      final workspace = await open(LocalWorkspaceStorage(db));
      final task = Record.create(Kind.task, {'title': 'Retry later'});
      await workspace.save(task);
      expect(workspace.syncStatus, WorkspaceSync.storageError);
      expect(workspace.hasUnsavedLocalEdits, isTrue);
      expect(workspace.get(task.id), isNull);
      db.blocked = false;
      await workspace.retryLocalSave();
      expect(workspace.syncStatus, WorkspaceSync.clean);
      expect((await open()).get(task.id)?.title, 'Retry later');
    },
  );

  test('restores a closed timer and writes a due interval only once', () async {
    var now = DateTime.utc(2026, 12, 4);
    final first = FocusController.local(
      storage,
      'device-local',
      clock: () => now,
    );
    await first.start();
    await first.command('start', {'mode': 'countdown', 'countdown': 60});
    expect(first.timer?.running, isTrue);
    first.dispose();
    now = now.add(const Duration(seconds: 83));
    final tabA = FocusController.local(
      storage,
      'device-local',
      clock: () => now,
    );
    final tabB = FocusController.local(
      storage,
      'device-local',
      clock: () => now,
    );
    addTearDown(tabA.dispose);
    addTearDown(tabB.dispose);
    await Future.wait([tabA.start(), tabB.start()]);
    await Future.wait([tabA.command('advance'), tabB.command('advance')]);
    await Future.wait([tabA.waitForLocalStorage(), tabB.waitForLocalStorage()]);
    await tabB.refresh();
    expect(tabB.active, isFalse);
    expect(tabB.entries.single['seconds'], 60);
    expect(tabB.entries.single['ended_at'], '2026-12-04T00:01:00.000Z');
    final snapshot = await storage.database.read(prefix: 'focus/history/');
    expect(snapshot.values.length, 1);
    await storage.clearWorkspace(snapshot.epoch);
    await tabB.refresh();
    expect(tabB.timer, isNull);
    expect(tabB.entries, isEmpty);
  });
}

class _BlockedWrites implements LocalDatabase {
  _BlockedWrites(this.delegate);
  final LocalDatabase delegate;
  bool blocked = true;

  @override
  Future<LocalSnapshot> read({String? prefix, Set<String> keys = const {}}) =>
      delegate.read(prefix: prefix, keys: keys);

  @override
  Future<void> write({
    Map<String, String?> expected = const {},
    Map<String, Object?> changes = const {},
    bool clearWorkspace = false,
  }) async {
    if (blocked) throw const FileSystemException('Storage is full');
    await delegate.write(
      expected: expected,
      changes: changes,
      clearWorkspace: clearWorkspace,
    );
  }

  @override
  Future<bool?> requestPersistence() => delegate.requestPersistence();

  @override
  Future<int> usage() => delegate.usage();
}
