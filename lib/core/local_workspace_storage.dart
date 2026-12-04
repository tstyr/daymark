import 'dart:convert';
import 'dart:typed_data';

import 'local_database.dart';
import 'record.dart';
import 'workspace_storage.dart';

class LocalWorkspaceStorage implements WorkspaceStorage {
  const LocalWorkspaceStorage(this.database);
  final LocalDatabase database;

  static const rowPrefix = 'row/';
  static const mediaPrefix = 'media/';
  static const focusPrefix = 'focus/';

  @override
  Future<String?> read(String key) async =>
      (await database.read(keys: {key})).values[key] as String?;

  @override
  Future<void> write(String key, String value) =>
      database.write(changes: {key: value});

  @override
  Future<void> remove(String key) => database.write(changes: {key: null});

  Future<LocalSnapshot> rows() => database.read(prefix: rowPrefix);
  Future<LocalSnapshot> metadata() => database.read();

  Record decodeRecord(Object value) =>
      Record.fromJson(jsonDecode(value as String) as Map<String, dynamic>);

  Future<void> saveRows({
    required String? epoch,
    required Iterable<({Record? before, Record after})> mutations,
  }) async {
    await database.write(
      expected: {
        localEpochKey: epoch,
        for (final edit in mutations)
          '$rowPrefix${edit.after.id}': edit.before == null
              ? null
              : jsonEncode(edit.before!.toJson()),
      },
      changes: {
        for (final edit in mutations)
          '$rowPrefix${edit.after.id}': jsonEncode(edit.after.toJson()),
      },
    );
  }

  Future<void> clearWorkspace(String? epoch) => database.write(
    expected: {localEpochKey: epoch},
    changes: {localEpochKey: newId()},
    clearWorkspace: true,
  );

  Future<Uint8List?> media(String card, String kind) async {
    final key = '$mediaPrefix$card/$kind';
    return (await database.read(keys: {key})).values[key] as Uint8List?;
  }

  Future<void> saveMedia(
    String? epoch,
    String card,
    String kind,
    Uint8List? blob,
  ) => database.write(
    expected: {localEpochKey: epoch},
    changes: {'$mediaPrefix$card/$kind': blob},
  );
}
