import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/demo.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DaymarkApp(samples: demoRecords));
}
