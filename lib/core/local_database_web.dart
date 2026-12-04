import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'local_database.dart';
import 'local_workspace_storage.dart';

Future<LocalWorkspaceStorage> openLocalWorkspaceStorage() async =>
    LocalWorkspaceStorage(await IndexedLocalDatabase.open('daymark-local'));

class IndexedLocalDatabase implements LocalDatabase {
  IndexedLocalDatabase._(this._db);
  final web.IDBDatabase _db;
  static const _table = 'local_data';

  static Future<IndexedLocalDatabase> open(String name) {
    final request = web.window.indexedDB.open(name, 1);
    final opened = Completer<IndexedLocalDatabase>();
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_table)) db.createObjectStore(_table);
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (opened.isCompleted) {
        db.close();
        return;
      }
      db.onversionchange = ((web.Event _) => db.close()).toJS;
      opened.complete(IndexedLocalDatabase._(db));
    }).toJS;
    void fail(String message) {
      if (!opened.isCompleted) opened.completeError(StateError(message));
    }

    request.onerror = ((web.Event _) => fail('Could not open IndexedDB')).toJS;
    request.onblocked = ((web.Event _) => fail(
      'Close other Daymark windows before upgrading storage',
    )).toJS;
    return opened.future;
  }

  static web.IDBKeyRange _range(String prefix) =>
      web.IDBKeyRange.bound(prefix.toJS, '$prefix\uffff'.toJS, false, true);

  static Object? _value(JSAny? value) {
    if (value == null) return null;
    if (value.isA<JSUint8Array>()) {
      return Uint8List.fromList((value as JSUint8Array).toDart);
    }
    return (value as JSString).toDart;
  }

  static void _when(web.IDBRequest request, void Function(JSAny? value) next) {
    request.onsuccess = ((web.Event _) => next(request.result)).toJS;
  }

  static Future<T> _done<T>(
    web.IDBTransaction transaction,
    T Function() result,
  ) {
    final finish = Completer<T>();
    transaction.oncomplete = ((web.Event _) {
      try {
        finish.complete(result());
      } catch (error, stack) {
        finish.completeError(error, stack);
      }
    }).toJS;
    transaction.onabort = ((web.Event _) {
      finish.completeError(
        StateError(transaction.error?.name ?? 'IndexedDB transaction aborted'),
      );
    }).toJS;
    return finish.future;
  }

  @override
  Future<LocalSnapshot> read({String? prefix, Set<String> keys = const {}}) {
    final transaction = _db.transaction(_table.toJS, 'readonly');
    final store = transaction.objectStore(_table);
    final values = <String, Object>{};
    List<String>? rangeKeys;
    List<Object?>? rangeValues;
    final result = _done(transaction, () {
      if (rangeKeys != null && rangeValues != null) {
        for (var i = 0; i < rangeKeys!.length; i++) {
          if (rangeValues![i] case final Object value) {
            values[rangeKeys![i]] = value;
          }
        }
      }
      final epoch = values.remove(localEpochKey) as String?;
      final revision = localRevision(values.remove(localRevisionKey));
      return LocalSnapshot(values, epoch, revision);
    });
    for (final key in {...keys, localEpochKey, localRevisionKey}) {
      _when(store.get(key.toJS), (raw) {
        if (_value(raw) case final Object value) values[key] = value;
      });
    }
    if (prefix != null) {
      final range = _range(prefix);
      _when(store.getAllKeys(range), (raw) {
        rangeKeys = (raw as JSArray<JSString>).toDart
            .map((item) => item.toDart)
            .toList();
      });
      _when(store.getAll(range), (raw) {
        rangeValues = (raw as JSArray<JSAny?>).toDart.map(_value).toList();
      });
    }
    return result;
  }

  @override
  Future<void> write({
    Map<String, String?> expected = const {},
    Map<String, Object?> changes = const {},
    bool clearWorkspace = false,
  }) {
    final transaction = _db.transaction(
      _table.toJS,
      'readwrite',
      web.IDBTransactionOptions(durability: 'strict'),
    );
    final store = transaction.objectStore(_table);
    final keys = {...expected.keys, localRevisionKey};
    var pending = keys.length;
    var conflict = false;
    var revision = 0;
    final result = _done<void>(transaction, () {
      if (conflict) throw const LocalConflict();
    });
    for (final key in keys) {
      _when(store.get(key.toJS), (raw) {
        final current = _value(raw);
        if (key == localRevisionKey) revision = localRevision(current);
        if (expected.containsKey(key) && current != expected[key]) {
          conflict = true;
        }
        if (--pending != 0 || conflict) return;
        try {
          if (clearWorkspace) {
            for (final prefix in ['row/', 'media/', 'focus/']) {
              store.delete(_range(prefix));
            }
          }
          for (final entry in {
            ...changes,
            localRevisionKey: (revision + 1).toString(),
          }.entries) {
            switch (entry.value) {
              case null:
                store.delete(entry.key.toJS);
              case final Uint8List bytes:
                store.put(bytes.toJS, entry.key.toJS);
              case final String text:
                store.put(text.toJS, entry.key.toJS);
              default:
                throw StateError('Invalid IndexedDB value');
            }
          }
        } catch (_) {
          transaction.abort();
        }
      });
    }
    return result;
  }

  @override
  Future<int> usage() async {
    var bytes = 0;
    final transaction = _db.transaction(_table.toJS, 'readonly');
    final store = transaction.objectStore(_table);
    final result = _done(transaction, () => bytes);
    for (final prefix in ['row/', 'media/', 'focus/']) {
      final request = store.openCursor(_range(prefix));
      _when(request, (raw) {
        if (raw == null) return;
        final cursor = raw as web.IDBCursorWithValue;
        if (_value(cursor.value) case final Object value) {
          bytes += localValueBytes(value);
        }
        cursor.continue_();
      });
    }
    return result;
  }

  @override
  Future<bool?> requestPersistence() async {
    try {
      return (await web.window.navigator.storage.persist().toDart).toDart;
    } catch (_) {
      return null;
    }
  }
}
