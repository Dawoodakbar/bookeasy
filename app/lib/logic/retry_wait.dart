import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';

/// Counts down the seconds until trying again is allowed.
class RetryWait extends ChangeNotifier {
  RetryWait({this._now = DateTime.now});

  final DateTime Function() _now;
  Timer? _timer;
  int _secondsLeft = 0;
  int get secondsLeft => _secondsLeft;
  bool get isWaiting => _secondsLeft > 0;

  /// Stops an older countdown. Null means there is nothing to wait for.
  void start(RetryWaitTime? wait) {
    _timer?.cancel();
    _secondsLeft = wait == null
        ? 0
        : _secondsUntil(wait.until).clamp(0, wait.length.inSeconds);
    if (wait != null && isWaiting) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        // The phone pauses timers while the app is in the background, and the
        // clock shows how much time really went by.
        _secondsLeft = max(0, min(_secondsLeft - 1, _secondsUntil(wait.until)));
        if (!isWaiting) timer.cancel();
        notifyListeners();
      });
    }
    notifyListeners();
  }

  int _secondsUntil(DateTime time) =>
      (time.difference(_now()).inMilliseconds / 1000).ceil();

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
