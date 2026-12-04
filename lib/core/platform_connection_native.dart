import 'dart:io';

Future<String?> readPublicConnection() async {
  if (!Platform.isWindows) return null;
  final path = Uri.file(
    Platform.resolvedExecutable,
  ).resolve('daymark.connection.json');
  final file = File.fromUri(path);
  try {
    if (await file.length() <= 8192) return await file.readAsString();
  } on FileSystemException {
    // The portable app works with build-time or optional runtime settings.
  }
  return null;
}
