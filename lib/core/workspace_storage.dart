import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class WorkspaceStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

class SecureWorkspaceStorage implements WorkspaceStorage {
  const SecureWorkspaceStorage();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> remove(String key) => _storage.delete(key: key);
}
