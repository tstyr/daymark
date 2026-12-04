import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/demo.dart';
import 'core/browser_auth.dart'
    if (dart.library.js_interop) 'core/browser_auth_web.dart';
import 'core/config.dart';

Future<void> main() async {
  final oauthReturn = takeOAuthReturn();
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb && (Uri.base.path == '/demo/' || Uri.base.path == '/demo')) {
    runApp(DaymarkApp(samples: demoRecords));
    return;
  }
  await AppConfig.loadConnection();
  runApp(DaymarkApp(oauthReturn: oauthReturn));
}
