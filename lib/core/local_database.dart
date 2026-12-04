import 'dart:typed_data';

import 'local_database_native.dart'
    if (dart.library.js_interop) 'local_database_web.dart'
    as platform;
import 'local_workspace_storage.dart';

Future<LocalWorkspaceStorage> openLocalWorkspaceStorage() =>
    platform.openLocalWorkspaceStorage();

const localEpochKey = 'meta/epoch';
const localRevisionKey = 'meta/revision';

class LocalConflict implements Exception {
  const LocalConflict();
}

class LocalSnapshot {
  const LocalSnapshot(this.values, this.epoch, this.revision);
  final Map<String, Object> values;
  final String? epoch;
  final int revision;
}

abstract interface class LocalDatabase {
  Future<LocalSnapshot> read({String? prefix, Set<String> keys = const {}});
  Future<void> write({
    Map<String, String?> expected = const {},
    Map<String, Object?> changes = const {},
    bool clearWorkspace = false,
  });
  Future<int> usage();
  Future<bool?> requestPersistence();
}

int localRevision(Object? value) => int.tryParse(value as String? ?? '') ?? 0;

int localValueBytes(Object value) =>
    value is Uint8List ? value.length : (value as String).length * 2;
