import 'dart:convert';

import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/core/workspace_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class TestStorage implements WorkspaceStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  Future<void> write(String key, String value) async => values[key] = value;
}

void main() {
  test(
    'reopens queued edits, review operations and unsolved conflicts offline',
    () async {
      final storage = TestStorage();
      final transport = MockClient(
        (request) async => throw ClientException('offline'),
      );
      final client = SupabaseClient(
        'http://127.0.0.1:9',
        'public-client',
        httpClient: transport,
      );
      addTearDown(client.dispose);

      final workspace = Workspace.cloud(client, 'test-owner', storage: storage);
      final task = Record.create(Kind.task, {'title': 'Offline task'});
      final note = Record.create(Kind.note, {'body': 'Offline note'});
      final review = Record.create(Kind.studyReview, {'rating': 'good'});
      await workspace.saveMany([task, note, review]);
      workspace.conflicts[task.id] = task.change({
        'title': 'Remote task',
      }, version: 2);
      await workspace.save(note.change({'body': 'Edited offline'}));
      final snapshot = jsonDecode(storage.values.values.single) as Map;
      final operationIds = (snapshot['queue'] as List)
          .map((item) => (item as Map)['operation'])
          .toList();
      workspace.dispose();

      final restarted = Workspace.cloud(client, 'test-owner', storage: storage);
      addTearDown(restarted.dispose);
      await restarted.start();
      expect(restarted.pending, operationIds.length);
      expect(restarted.get(note.id)?.string('body'), 'Edited offline');
      expect(restarted.get(review.id)?.string('rating'), 'good');
      expect(restarted.conflicts[task.id]?.title, 'Remote task');
      expect(restarted.syncStatus, WorkspaceSync.conflict);
      final savedAgain = jsonDecode(storage.values.values.single) as Map;
      expect(
        (savedAgain['queue'] as List).map((item) => (item as Map)['operation']),
        operationIds,
      );

      final demo = Workspace.demo(const []);
      addTearDown(demo.dispose);
      await demo.start();
      expect(demo.get(note.id), isNull);
      expect(demo.pending, 0);
    },
  );
}
