import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'local_database.dart';
import 'local_workspace_storage.dart';

Future<LocalWorkspaceStorage> openLocalWorkspaceStorage() async {
  final folder = await getApplicationSupportDirectory();
  await folder.create(recursive: true);
  return LocalWorkspaceStorage(
    SqliteLocalDatabase(
      '${folder.path}${Platform.pathSeparator}daymark-local.sqlite',
    ),
  );
}

class SqliteLocalDatabase implements LocalDatabase {
  const SqliteLocalDatabase(this.path);
  final String path;

  static T _database<T>(String path, T Function(Database db) run) {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA busy_timeout=5000');
      db.execute('PRAGMA journal_mode=WAL');
      db.execute('PRAGMA synchronous=FULL');
      db.execute('BEGIN IMMEDIATE');
      try {
        final version = db.userVersion;
        if (version == 0) {
          db.execute(
            'CREATE TABLE IF NOT EXISTS local_data(key TEXT PRIMARY KEY, value BLOB NOT NULL)',
          );
          db.userVersion = 1;
        } else if (version != 1) {
          throw StateError('Unsupported local database version');
        }
        final result = run(db);
        db.execute('COMMIT');
        return result;
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    } finally {
      db.close();
    }
  }

  static Object? _value(Database db, String key) => db.select(
    'SELECT value FROM local_data WHERE key = ?',
    [key],
  ).firstOrNull?['value'];

  @override
  Future<LocalSnapshot> read({String? prefix, Set<String> keys = const {}}) {
    final location = path;
    return Isolate.run(
      () => _database(location, (db) {
        final values = <String, Object>{
          if (prefix != null)
            for (final row in db.select(
              'SELECT key,value FROM local_data WHERE key >= ? AND key < ?',
              [prefix, '$prefix\uffff'],
            ))
              row['key'] as String: row['value'] as Object,
          for (final key in keys)
            if (_value(db, key) case final Object value) key: value,
        };
        return LocalSnapshot(
          values,
          _value(db, localEpochKey) as String?,
          localRevision(_value(db, localRevisionKey)),
        );
      }),
    );
  }

  @override
  Future<void> write({
    Map<String, String?> expected = const {},
    Map<String, Object?> changes = const {},
    bool clearWorkspace = false,
  }) {
    final location = path;
    return Isolate.run(
      () => _database(location, (db) {
        for (final check in expected.entries) {
          if (_value(db, check.key) != check.value) throw const LocalConflict();
        }
        final revision = localRevision(_value(db, localRevisionKey)) + 1;
        if (clearWorkspace) {
          db.execute(
            "DELETE FROM local_data WHERE key LIKE 'row/%' OR key LIKE 'focus/%' OR key LIKE 'media/%'",
          );
        }
        final put = db.prepare(
          'INSERT INTO local_data VALUES (?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
        );
        final remove = db.prepare('DELETE FROM local_data WHERE key=?');
        try {
          for (final edit in {
            ...changes,
            localRevisionKey: revision.toString(),
          }.entries) {
            if (edit.value == null) {
              remove.execute([edit.key]);
            } else {
              put.execute([edit.key, edit.value]);
            }
          }
        } finally {
          put.close();
          remove.close();
        }
      }),
    );
  }

  @override
  Future<int> usage() {
    final location = path;
    return Isolate.run(
      () => _database(
        location,
        (db) =>
            db
                    .select(
                      "SELECT coalesce(sum(length(CAST(value AS BLOB))), 0) AS bytes FROM local_data WHERE key LIKE 'row/%' OR key LIKE 'focus/%' OR key LIKE 'media/%'",
                    )
                    .single['bytes']
                as int,
      ),
    );
  }

  @override
  Future<bool?> requestPersistence() async => null;
}
