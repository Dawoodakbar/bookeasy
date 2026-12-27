import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import 'unexpected_errors.dart';

sealed class LoadState<T> {
  const LoadState();
}

class Loading<T> extends LoadState<T> {
  const Loading();
}

class LoadFailed<T> extends LoadState<T> {
  const LoadFailed(this.error);
  final ApiException error;

  /// True when it does not exist any more, so trying again will not help.
  bool get isGone => error.isGone;
}

class Loaded<T> extends LoadState<T> {
  const Loaded(this.value);
  final T value;
}

/// Loads one thing from the API and keeps it.
abstract class LoadController<T> extends ChangeNotifier {
  LoadState<T> _state = const Loading();
  LoadState<T> get state => _state;

  /// The loaded value, or null while there is none.
  T? get value => switch (_state) {
    Loaded(:final value) => value,
    _ => null,
  };

  /// Goes up with every change, so late answers to older loads are ignored.
  int _operation = 0;
  bool _disposed = false;

  /// After this, nothing is stored any more, so nothing may be requested.
  @protected
  bool get isDisposed => _disposed;

  /// Called every time it turns out not to exist any more.
  VoidCallback? onGone;

  @protected
  Future<T> fetch();

  /// Used by [refresh], while the old value is still on screen.
  @protected
  Future<T> fetchAgain() => fetch();

  @protected
  int get operation => _operation;

  void _setState(LoadState<T> state) {
    if (_disposed) return;
    _state = state;
    notifyListeners();
    if (state case LoadFailed(isGone: true)) onGone?.call();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Turns a mistake in the app into an error with a way to try again, because
  /// otherwise the loading state would never end.
  @protected
  static ApiException failureOf(Object error, StackTrace stack) {
    if (error is ApiException) return error;
    logUnexpected(error, stack, during: 'while loading');
    return const ApiException(ApiErrorKind.app);
  }

  /// Shows loading before the request starts, and ignores older answers.
  @protected
  void startLoading() {
    _operation++;
    _setState(Loading<T>());
  }

  /// Loads with a loading state, for the first time or after an error.
  Future<void> load() async {
    if (_disposed) return;
    final operation = ++_operation;
    _setState(Loading<T>());
    LoadState<T> result;
    try {
      result = Loaded(await fetch());
    } catch (error, stack) {
      result = LoadFailed(failureOf(error, stack));
    }
    if (operation == _operation) _setState(result);
  }

  /// Why the last [refresh] failed, while the old value is still shown.
  ApiException? _refreshError;
  ApiException? get refreshError => _refreshError;

  /// Why the newest value is not here.
  @protected
  ApiException? get lastError => switch (_state) {
    LoadFailed(:final error) => error,
    _ => _refreshError,
  };

  /// Loads again while the old value stays on screen. Returns whether the
  /// value is now up to date; when it fails, the old value is kept.
  Future<bool> refresh() async {
    if (_disposed) return false;
    _refreshError = null;
    if (_state is! Loaded<T>) {
      await load();
      return _state is Loaded<T>;
    }
    final operation = ++_operation;
    try {
      final value = await fetchAgain();
      if (operation != _operation) return false;
      _setState(Loaded(value));
      return true;
    } catch (error, stack) {
      final failure = failureOf(error, stack);
      if (operation == _operation) {
        // The old value is not just old but wrong.
        if (failure.isGone) {
          _setState(LoadFailed(failure));
        } else {
          _refreshError = failure;
          notifyListeners();
        }
      }
      return false;
    }
  }

  /// Loads again after [error] made it unclear what was saved. When the server
  /// cannot be reached, it only remembers that the value may be old.
  @protected
  Future<bool> refreshAfter(ApiException error) async {
    if (!error.serverIsUnreachable) return refresh();
    if (_disposed) return false;
    _operation++;
    if (_state is Loaded<T>) {
      _refreshError = error;
      notifyListeners();
    } else {
      _setState(LoadFailed(error));
    }
    return false;
  }

  /// Stops showing a value that may be wrong. Trying again loads it.
  @protected
  void fail(ApiException error) {
    _operation++;
    _setState(LoadFailed(error));
  }

  /// Adds to the value without making a running load old.
  @protected
  void amend(T value) => _setState(Loaded(value));

  /// Shows a value that the server has just confirmed.
  @protected
  void apply(T value) {
    _operation++;
    _setState(Loaded(value));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// What one form has tried to create so far. The form keeps it between saves,
/// so that saving again after a lost answer can look for the first try.
class CreateAttempt<D> {
  /// The items that existed before the first try.
  Set<String>? _knownIds;

  /// Every version that was sent without a clear answer.
  final _sent = <D>[];

  /// The item an earlier try turned out to have saved.
  String? _savedId;
}

/// A list where items can be created, changed and removed. Every method throws
/// an [ApiException] when the change did not happen.
abstract class ListController<T> extends LoadController<List<T>> {
  ListController({this.onChanged});

  /// Called after every change that was, or may have been, saved.
  final ChangeCallback? onChanged;

  Future<R> _reporting<R>(Future<R> Function() change) =>
      reportChange(change, onChanged);

  @protected
  String idOf(T item);

  @protected
  int compare(T a, T b);

  /// Creates an item without ever making a duplicate on purpose. When an
  /// earlier try got no answer, the list is loaded first, and an item saved by
  /// that try is used. [replace] then gives it the new [details]; it returns
  /// null when it removed the item instead, so it has to be sent again.
  @protected
  Future<T> createItem<D>(
    CreateAttempt<D> attempt,
    D details, {
    required Future<T> Function() send,
    required bool Function(T item, D details) isSame,
    required Future<T?> Function(String id) replace,
  }) => _reporting(() async {
    if (attempt._sent.isNotEmpty && attempt._savedId == null) {
      if (!await refresh()) {
        throw UnconfirmedException(lastError, checked: false);
      }
      final saved = _findSaved(attempt, details, isSame);
      if (saved != null && isSame(saved, details)) return saved;
      attempt._savedId = saved == null ? null : idOf(saved);
    }

    if (attempt._savedId case final id?) {
      try {
        if (await replace(id) case final item?) return item;
        attempt._savedId = null;
      } on ApiException catch (error) {
        if (error.isGone) attempt._savedId = null;
        rethrow;
      }
    }

    if (attempt._knownIds == null) {
      // Without the list, a new item could not be told from an old one.
      if (value == null && !await refresh()) throw NotSentException(lastError);
      attempt._knownIds = {...value!.map(idOf)};
    }

    attempt._sent.add(details);
    try {
      final item = await send();
      _put(item);
      return item;
    } on ApiException catch (error) {
      if (!error.isUncertain) {
        attempt._sent.removeLast();
        if (attempt._sent.isEmpty) attempt._knownIds = null;
        rethrow;
      }
      final checked = await refreshAfter(error);
      if (checked) {
        final saved = _findSaved(attempt, details, isSame);
        if (saved != null && isSame(saved, details)) return saved;
      } else {
        // The list on screen may be missing the item, so stop showing it.
        fail(lastError ?? error);
      }
      throw UnconfirmedException(error, checked: checked);
    }
  });

  /// Finds an item that appeared since the first try, preferring one that
  /// already has the latest [details].
  T? _findSaved<D>(
    CreateAttempt<D> attempt,
    D details,
    bool Function(T item, D details) isSame,
  ) {
    final added = [
      for (final item in value!)
        if (!attempt._knownIds!.contains(idOf(item))) item,
    ];
    return added.where((item) => isSame(item, details)).firstOrNull ??
        added
            .where((item) => attempt._sent.any((sent) => isSame(item, sent)))
            .firstOrNull;
  }

  @protected
  Future<T> updateItem(Future<T> Function() request) => _reporting(() async {
    try {
      final item = await request();
      _put(item);
      return item;
    } on ApiException catch (error) {
      if (error.isUncertain || error.isGone) await refreshAfter(error);
      rethrow;
    }
  });

  @protected
  Future<void> removeItem(String id, Future<void> Function() request) =>
      _reporting(() async {
        try {
          await request();
        } on ApiException catch (error) {
          if (error.isUncertain) {
            final gone =
                await refreshAfter(error) &&
                !value!.any((item) => idOf(item) == id);
            if (gone) return;
          }
          // Already removed on another device, which is what the user wanted.
          if (!error.isGone) rethrow;
        }
        if (value case final items?) {
          apply([
            for (final item in items)
              if (idOf(item) != id) item,
          ]);
        }
      });

  void _put(T item) {
    final items = value;
    // A first load is still running, and its answer may be older than this.
    if (items == null) {
      load();
      return;
    }
    apply(
      [
        for (final other in items)
          if (idOf(other) != idOf(item)) other,
        item,
      ]..sort(compare),
    );
  }
}

/// Gets the error when it is not clear whether the change was saved.
typedef ChangeCallback = void Function([ApiException? error]);

/// Runs [change] and calls [onChanged] when it was, or may have been, saved.
Future<R> reportChange<R>(
  Future<R> Function() change,
  ChangeCallback? onChanged,
) async {
  try {
    final result = await change();
    onChanged?.call();
    return result;
  } on ApiException catch (error) {
    if (error.isUncertain) onChanged?.call(error);
    rethrow;
  }
}
