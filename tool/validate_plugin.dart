import 'dart:io';

import 'package:daymark/core/plugin_manifest.dart';

void main(List<String> args) {
  if (args.length != 3) {
    stderr.writeln(
      'Usage: dart run tool/validate_plugin.dart FILE DAYMARK_VERSION PLATFORM',
    );
    exitCode = 2;
    return;
  }
  try {
    final file = File(args[0]);
    if (file.lengthSync() > pluginManifestLimit) {
      throw const FormatException('Manifest exceeds 4096 bytes');
    }
    final plugin = PluginManifest.parse(file.readAsStringSync());
    if (!plugin.compatible(args[1], args[2])) {
      throw const FormatException('Incompatible platform or Daymark version');
    }
    stdout.writeln(
      '${plugin.id} ${plugin.version} supports API $pluginApiVersion',
    );
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } on FileSystemException catch (_) {
    stderr.writeln('Could not read the manifest file');
    exitCode = 1;
  }
}
