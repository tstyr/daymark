import 'dart:js_interop';

import 'package:web/web.dart';

void Function() watchReconnect(void Function() reconnect) {
  final listener = ((Event _) => reconnect()).toJS;
  window.addEventListener('online', listener);
  return () => window.removeEventListener('online', listener);
}
