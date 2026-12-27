import 'package:flutter/foundation.dart';

/// Writes down a mistake in the app without anything personal. The text of an
/// exception can hold names, emails or tokens, so only its type is written.
void logUnexpected(Object error, StackTrace? stack, {String? during}) {
  debugPrint(
    'Unexpected ${error.runtimeType}${during == null ? '' : ' $during'}\n'
    '${stack ?? StackTrace.empty}',
  );
}

/// Makes sure that no error goes unnoticed. People who build the app see
/// everything; an app in use writes only the short, private lines.
void handleUnexpectedErrors({bool debug = kDebugMode}) {
  if (debug) {
    FlutterError.onError = FlutterError.presentError;
    // False means that Flutter prints the error itself.
    PlatformDispatcher.instance.onError = (_, _) => false;
    return;
  }
  FlutterError.onError = (details) => logUnexpected(
    details.exception,
    details.stack,
    during: 'in ${details.library ?? 'the app'}',
  );
  PlatformDispatcher.instance.onError = (error, stack) {
    logUnexpected(error, stack);
    return true;
  };
}
