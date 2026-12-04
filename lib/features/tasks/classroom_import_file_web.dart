import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<String?> pickClassroomCalendarFile() {
  final result = Completer<String?>();
  final picker = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.ics,text/calendar';
  void cancel(web.Event _) {
    if (!result.isCompleted) result.complete(null);
  }

  Future<void> read(web.Event _) async {
    if (result.isCompleted) return;
    final file = picker.files?.item(0);
    if (file == null) {
      result.complete(null);
      return;
    }
    if (!file.name.toLowerCase().endsWith('.ics') ||
        file.size > 2 * 1024 * 1024) {
      result.completeError(
        const FormatException('Expected an ICS file up to 2 MiB'),
      );
      return;
    }
    try {
      final content = (await file.text().toDart).toDart;
      if (!result.isCompleted) result.complete(content);
    } catch (error, stack) {
      if (!result.isCompleted) result.completeError(error, stack);
    }
  }

  final onCancel = cancel.toJS;
  final onChange = ((web.Event event) => unawaited(read(event))).toJS;
  picker.addEventListener('cancel', onCancel);
  picker.addEventListener('change', onChange);
  picker.click();
  return result.future.whenComplete(() {
    picker.removeEventListener('cancel', onCancel);
    picker.removeEventListener('change', onChange);
  });
}
