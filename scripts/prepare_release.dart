import 'dart:convert';
import 'dart:io';

void main() {
  final config = File('.dart_tool/package_config.json');
  if (!config.existsSync()) {
    stderr.writeln('Run flutter pub get from the Daymark project root first.');
    exitCode = 1;
    return;
  }
  final data = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
  final packages = data['packages'] as List<dynamic>;
  const name = 'daymark_generated_release';
  packages.removeWhere((package) => (package as Map)['name'] == name);

  // Flutter 3.44 records the generated registrant URI in its AOT snapshot.
  // Give the generated file a package URI so the snapshot can refer to it
  // without storing the absolute path of the development machine.
  packages.add({
    'name': name,
    'rootUri': 'flutter_build/',
    'packageUri': '',
    'languageVersion': '3.12',
  });
  final temporary = File('${config.path}.daymark-tmp');
  temporary.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
  temporary.renameSync(config.path);
}
