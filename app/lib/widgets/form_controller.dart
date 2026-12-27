import 'package:material_ui/material_ui.dart';

import '../api/api_exception.dart';
import '../error_messages.dart';
import '../logic/retry_wait.dart';
import '../logic/unexpected_errors.dart';

/// One field, known by its name in the request, such as `email`.
class FieldHandle {
  FieldHandle._(this._onChanged);

  final VoidCallback _onChanged;
  final key = GlobalKey<FormFieldState<Object?>>();
  final focus = FocusNode();
  String? _serverError;
  bool _clearing = false;

  /// Checks with [local] first, and then shows what the server said.
  FormFieldValidator<T> check<T>([FormFieldValidator<T>? local]) =>
      (value) => _clearing ? null : local?.call(value) ?? _serverError;

  /// Call this when the user changes the value. The old mistake may be fixed,
  /// so it is not shown any more.
  void changed([Object? _]) {
    _serverError = null;
    if (hasError) {
      _clearing = true;
      key.currentState!.validate();
      _clearing = false;
    }
    _onChanged();
  }

  bool get hasError => key.currentState?.hasError ?? false;
}

/// Scrolls as little as possible. The start wins when not everything fits.
void scrollToShow(BuildContext context) {
  for (final policy in const [
    ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  ]) {
    Scrollable.ensureVisible(context, alignmentPolicy: policy);
  }
}

/// What every form that is sent to the server does the same way: it checks the
/// fields, sends once, and shows what went wrong next to the right field.
class FormController extends ChangeNotifier {
  FormController({this._error}) {
    _wait.addListener(notifyListeners);
  }

  final key = GlobalKey<FormState>();
  final _fields = <String, FieldHandle>{};
  final _wait = RetryWait();
  bool _disposed = false;

  FieldHandle operator [](String name) =>
      _fields.putIfAbsent(name, () => FieldHandle._(() => _changed(name)));

  /// Removes a message that is about what the user has just changed. Others,
  /// such as a wait or a save that may have worked, stay.
  void _changed(String name) {
    final error = _error;
    if (error == null) return;
    final allFixed =
        identical(error, _fixFields) &&
        !_fields.values.any((field) => field.hasError);
    if (!allFixed && error.field != name) return;
    _error = null;
    notifyListeners();
  }

  bool _busy = false;
  bool get busy => _busy;

  /// The message for the whole form.
  ErrorInfo? _error;
  ErrorInfo? get error => _error;

  /// Whether wrong fields are marked. They get the attention, not [error].
  bool _marksFields = false;
  bool get marksFields => _marksFields;

  /// Whether any try so far may have been saved without a clear answer.
  bool _maybeSaved = false;
  bool get maybeSaved => _maybeSaved;

  int get secondsToWait => _wait.secondsLeft;
  bool get waitIsOver => _error?.wait != null && !_wait.isWaiting;

  /// Runs [send] when all fields are fine. Returns whether it worked. The form
  /// then stays busy, because it is about to close; see [release].
  Future<bool> submit(
    Future<void> Function() send, {
    required ErrorInfo Function(ApiException error) describe,
  }) async {
    if (_busy || _wait.isWaiting) return false;
    // What the server refused before may be fine now.
    for (final field in _fields.values) {
      field._serverError = null;
    }
    final wrong = key.currentState!.validateGranularly();
    if (wrong.isNotEmpty) {
      _marksFields = true;
      _error = _summary(wrong.length);
      notifyListeners();
      _focusOn(wrong.first);
      return false;
    }

    final focus = FocusManager.instance.primaryFocus;
    _busy = true;
    _marksFields = false;
    _error = null;
    notifyListeners();
    try {
      await send();
      return true;
    } on ApiException catch (error) {
      if (error.isUncertain) _maybeSaved = true;
      _fail(describe(error), error.fields, focus);
    } catch (error, stack) {
      logUnexpected(error, stack, during: 'while sending a form');
      _maybeSaved = true;
      _fail(describe(const ApiException(ApiErrorKind.app)), const {}, focus);
    }
    return false;
  }

  /// Makes the form usable again after a [submit] that worked.
  void release() {
    _busy = false;
    notifyListeners();
  }

  /// One mistake is clear from its field, which gets the focus.
  static ErrorInfo? _summary(int mistakes) => mistakes > 1 ? _fixFields : null;
  static const _fixFields = ErrorInfo(checkFieldsMessage);

  void _fail(ErrorInfo info, Map<String, String> fields, FocusNode? focus) {
    if (_disposed) return;
    final elsewhere = <String>{};
    var marked = 0;
    for (final MapEntry(key: name, value: text) in fields.entries) {
      final field = _fields[name];
      if (field?.key.currentState == null) {
        elsewhere.add(fieldMessage(text));
      } else {
        field!._serverError = fieldMessage(text);
        marked++;
      }
    }
    _busy = false;
    _marksFields = marked > 0;
    _error = marked == 0
        ? info
        : elsewhere.isEmpty
        ? _summary(marked)
        : ErrorInfo(elsewhere.join('\n'));
    _wait.start(info.wait);
    notifyListeners();

    if (marked > 0) {
      final wrong = key.currentState?.validateGranularly();
      if (wrong != null && wrong.isNotEmpty) return _focusOn(wrong.first);
    }
    // The fields could not hold focus while sending, so give it back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && focus?.context != null) focus!.requestFocus();
    });
  }

  /// Waits a frame, because fields cannot take focus while sending.
  void _focusOn(FormFieldState<Object?> state) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !state.mounted) return;
      _fields.values
          .where((field) => field.key.currentState == state)
          .firstOrNull
          ?.focus
          .requestFocus();
      scrollToShow(state.context);
    });
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _wait.dispose();
    for (final field in _fields.values) {
      field.focus.dispose();
    }
    super.dispose();
  }
}
