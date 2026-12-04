import 'package:supabase_flutter/supabase_flutter.dart';

Uri? takeOAuthReturn() => null;

void openWebAuth(Uri uri) =>
    throw UnsupportedError('Web auth requires a browser');

GotrueAsyncStorage browserPkceStorage(GotrueAsyncStorage fallback) => fallback;
