import 'package:flutter/foundation.dart';

import '../api/api_exception.dart';
import '../error_messages.dart';

sealed class LoadState<T> {
  const LoadState();
}

class Loading<T> extends LoadState<T> {
  const Loading();
}

class LoadFailed<T> extends LoadState<T> {
  const LoadFailed(this.message);
  final String message;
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

  @protected
  Future<T> fetch();

  void _setState(LoadState<T> state) {
    if (_disposed) return;
    _state = state;
    notifyListeners();
  }

  /// Loads with a loading state, for the first time or after an error.
  Future<void> load() async {
    final operation = ++_operation;
    _setState(Loading<T>());
    LoadState<T> result;
    try {
      result = Loaded(await fetch());
    } on ApiException catch (error) {
      result = LoadFailed(loadErrorMessage(error));
    }
    if (operation == _operation) _setState(result);
  }

  /// Loads again while the old value stays on screen. Returns whether the
  /// value is now up to date; when it fails, the old value is kept.
  Future<bool> refresh() async {
    if (_state is! Loaded<T>) {
      await load();
      return _state is Loaded<T>;
    }
    final operation = ++_operation;
    try {
      final value = await fetch();
      if (operation != _operation) return false;
      _setState(Loaded(value));
      return true;
    } on ApiException {
      return false;
    }
  }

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
  }) async {
    if (attempt._sent.isNotEmpty && attempt._savedId == null) {
      if (!await refresh()) {
        throw const UnconfirmedCreateException(checked: false);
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
        if (error.isNotFound) attempt._savedId = null;
        rethrow;
      }
    }

    if (attempt._knownIds == null) {
      // Without the list, a new item could not be told from an old one.
      if (value == null && !await refresh()) throw const NotSentException();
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
      final checked = await refresh();
      if (checked) {
        final saved = _findSaved(attempt, details, isSame);
        if (saved != null && isSame(saved, details)) return saved;
      } else {
        // The list on screen may be missing the item, so stop showing it.
        _setState(LoadFailed(loadErrorMessage(error)));
      }
      throw UnconfirmedCreateException(checked: checked);
    }
  }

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
  Future<T> updateItem(Future<T> Function() request) async {
    try {
      final item = await request();
      _put(item);
      return item;
    } on ApiException catch (error) {
      if (error.isUncertain || error.isNotFound) await refresh();
      rethrow;
    }
  }

  @protected
  Future<void> removeItem(String id, Future<void> Function() request) async {
    try {
      await request();
    } on ApiException catch (error) {
      if (error.isUncertain) {
        final gone = await refresh() && !value!.any((item) => idOf(item) == id);
        if (gone) return;
      }
      // Already removed on another device, which is what the user wanted.
      if (!error.isNotFound) rethrow;
    }
    if (value case final items?) {
      apply([
        for (final item in items)
          if (idOf(item) != id) item,
      ]);
    }
  }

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
