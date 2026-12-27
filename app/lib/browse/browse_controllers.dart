import 'dart:async';

import '../api/practices_api.dart';
import '../logic/load_controller.dart';
import '../models/practice.dart';

/// Searches practices a moment after the typing stops.
class PracticeSearchController extends LoadController<PracticeSearchResult> {
  PracticeSearchController(this._api);

  static const typingDelay = Duration(milliseconds: 350);

  final PracticesApi _api;
  Timer? _timer;

  String _text = '';
  String get text => _text;

  @override
  Future<PracticeSearchResult> fetch() => _api.search(_text);

  /// Shows loading at once, so that old results never look like the answer to
  /// the new text.
  void search(String text) {
    if (text.trim() == _text) return;
    _text = text.trim();
    startLoading();
    _timer?.cancel();
    _timer = Timer(typingDelay, load);
  }

  /// Skips the delay, or tries again after an error, for the Enter key.
  void searchNow() {
    if (_timer?.isActive ?? false) load();
    if (state is LoadFailed) load();
  }

  @override
  Future<void> load() {
    _timer?.cancel();
    return super.load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class PracticeController extends LoadController<Practice> {
  PracticeController(this._api, this._id, {Practice? loaded}) {
    if (loaded != null) apply(loaded);
  }

  final PracticesApi _api;
  final String _id;

  @override
  Future<Practice> fetch() => _api.practice(_id);
}
