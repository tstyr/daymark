import 'dart:async';

import 'package:http/http.dart' as http;

Future<String?> readPublicConnection() async {
  try {
    final response = await http
        .get(Uri.base.resolve('/daymark.connection.json'))
        .timeout(const Duration(seconds: 4));
    if (response.statusCode == 200 && response.bodyBytes.length <= 8192) {
      return response.body;
    }
  } on http.ClientException {
    // The sign-in screen can also be served before the backend is configured.
  } on TimeoutException {
    // Continue to the sign-in screen or isolated demo.
  }
  return null;
}
