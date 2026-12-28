import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api_error_code.dart';
import '../api/api_exception.dart';
import '../api/auth_api.dart';
import '../error_messages.dart';
import '../logic/unexpected_errors.dart';
import '../models/user.dart';
import 'token_store.dart';

sealed class AuthState {
  const AuthState();
}

/// Checking whether a saved login still works.
class AuthRestoring extends AuthState {
  const AuthRestoring();
}

/// The saved login could not be checked. Nothing was erased.
class AuthRestoreFailed extends AuthState {
  const AuthRestoreFailed(this.error);

  /// Null when this device could not read the token at all.
  final ApiException? error;
  bool get storageFailed => error == null;
}

class AuthSignedOut extends AuthState {
  const AuthSignedOut({this.reason, this.farewell});

  /// Why the user was signed out, when it was not their choice.
  final ApiException? reason;

  /// What the user has just done, when there is something to say about it.
  final String? farewell;
}

class AuthSignedIn extends AuthState {
  AuthSignedIn(this.user, {required this.token, this.savedOnDevice = true})
    : id = Object();

  AuthSignedIn._with(AuthSignedIn old, this.user)
    : id = old.id,
      token = old.token,
      savedOnDevice = old.savedOnDevice;

  /// The same for as long as this login lasts, also when [user] changes.
  final Object id;

  final User user;

  /// Kept here as well, because saving it on the device can fail.
  final String token;

  /// False when the token could not be saved, so the next start needs a login.
  final bool savedOnDevice;
}

class AuthController extends ChangeNotifier {
  AuthController({required this._api, required this._tokenStore});

  final AuthApi _api;
  final TokenStore _tokenStore;

  AuthState _state = const AuthRestoring();
  AuthState get state => _state;

  /// Null when nobody is logged in.
  User? get user => switch (_state) {
    AuthSignedIn(:final user) => user,
    _ => null,
  };

  /// Goes up with every operation, so late answers to older ones are ignored.
  int _operation = 0;

  bool _loggingOut = false;
  bool get loggingOut => _loggingOut;

  void _setState(AuthState state) {
    _state = state;
    notifyListeners();
  }

  /// Checks the saved token with the server. Only an answer that
  /// the token no longer works erases it.
  Future<void> restore() async {
    if (_loggingOut) return;
    final operation = ++_operation;
    _setState(const AuthRestoring());
    final result = await _restoredState(operation);
    if (operation == _operation) _setState(result);
  }

  Future<AuthState> _restoredState(int operation) async {
    final String? token;
    try {
      token = await _inOrder(_tokenStore.read);
    } catch (error, stack) {
      // Plugins can throw Errors as well as Exceptions, notably on web.
      logUnexpected(error, stack, during: 'while reading the saved login');
      return const AuthRestoreFailed(null);
    }
    if (token == null) return const AuthSignedOut();

    try {
      return AuthSignedIn(await _api.me(token), token: token);
    } on ApiException catch (error) {
      if (!error.endsSession) return AuthRestoreFailed(error);
      // A newer log in may have saved a new token; leave that one alone.
      final deleted = await _tryDelete(when: () => operation == _operation);
      if (!deleted) _cleanUpLater();
      return AuthSignedOut(reason: error);
    } catch (error, stack) {
      logUnexpected(error, stack, during: 'while checking the saved login');
      return const AuthRestoreFailed(ApiException(ApiErrorKind.app));
    }
  }

  /// Throws an [ApiException] when the server refuses or cannot be reached.
  Future<void> logIn({required String email, required String password}) =>
      _start(() => _api.logIn(email: email, password: password));

  /// Throws an [ApiException] when the server refuses or cannot be reached.
  Future<void> signUp({
    required String name,
    required String email,
    required String password,
    required UserRole role,
  }) => _start(
    () => _api.signUp(name: name, email: email, password: password, role: role),
  );

  /// Throws an [ApiException] when the server refuses or cannot be reached.
  Future<void> forgotPassword(String email) => _api.forgotPassword(email);

  /// Also logs in. Throws an [ApiException] when the server refuses or cannot
  /// be reached.
  Future<void> resetPassword({
    required String email,
    required String code,
    required String password,
  }) => _start(
    () => _api.resetPassword(email: email, code: code, password: password),
  );

  Future<void> sendEmailCode() =>
      _withSession((session) => _api.sendEmailCode(session.token));

  Future<void> confirmEmail(String code) => _withSession((session) async {
    final user = await _api.confirmEmail(session.token, code);
    if (_isCurrent(session)) _setState(AuthSignedIn._with(session, user));
  });

  Future<void> logOutEverywhere() => _withSession((session) async {
    await _api.logOutEverywhere(session.token);
    if (_isCurrent(session)) {
      await _signOut(force: true, farewell: loggedOutEverywhereMessage);
    }
  });

  Future<void> deleteAccount(String password) => _withSession((session) async {
    await _api.deleteAccount(session.token, password);
    if (_isCurrent(session)) {
      await _signOut(force: true, farewell: accountDeletedMessage);
    }
  });

  /// Runs a request of the current login, and ends that login when the server
  /// says so.
  Future<void> _withSession(
    Future<void> Function(AuthSignedIn session) request,
  ) async {
    final session = _state;
    if (session is! AuthSignedIn) return;
    try {
      await request(session);
    } on ApiException catch (error) {
      await onSessionError(session, error);
      rethrow;
    }
  }

  Future<void> _start(Future<AuthResult> Function() request) async {
    final operation = ++_operation;
    final result = await request();
    if (operation != _operation) return;

    var saved = true;
    try {
      await _inOrder(() async {
        await _tokenStore.write(result.token);
        _hasOldToken = false;
      });
    } catch (error, stack) {
      logUnexpected(error, stack, during: 'while saving the login');
      // The account is fine, so let the user in and tell them. A token from an
      // earlier login must not stay behind, or that login would come back.
      saved = false;
      if (!await _tryDelete()) _cleanUpLater();
    }
    if (operation != _operation) return;
    _setState(
      AuthSignedIn(result.user, token: result.token, savedOnDevice: saved),
    );
  }

  /// Returns false, and changes nothing, when a saved token could not be
  /// erased. When storage was already failing it signs out regardless, so the
  /// user is never stuck.
  Future<bool> logOut() async {
    if (_loggingOut) return true;
    final storageAlreadyFailed = switch (_state) {
      AuthRestoreFailed(:final storageFailed) => storageFailed,
      AuthSignedIn(:final savedOnDevice) => !savedOnDevice,
      _ => false,
    };
    return _signOut(force: storageAlreadyFailed);
  }

  /// Handles the errors that are about [session] itself. Does nothing when a
  /// newer session has started, so a late answer cannot end or change that one.
  Future<void> onSessionError(AuthSignedIn session, ApiException error) async {
    if (!_isCurrent(session)) return;
    if (error.endsSession) {
      await _signOut(force: true, reason: error);
    } else if (error.code == ApiErrorCode.ownersOnly) {
      await _reloadUser(session);
    }
  }

  bool _isCurrent(AuthSignedIn session) =>
      !_loggingOut &&
      switch (_state) {
        AuthSignedIn(:final id) => identical(id, session.id),
        _ => false,
      };

  bool _reloadingUser = false;

  /// The account has another role than the app thinks, so ask which one. A new
  /// state then opens the right area.
  Future<void> _reloadUser(AuthSignedIn session) async {
    if (_reloadingUser) return;
    _reloadingUser = true;
    try {
      final user = await _api.me(session.token);
      if (!_isCurrent(session) || user.role == session.user.role) return;
      _setState(
        AuthSignedIn(
          user,
          token: session.token,
          savedOnDevice: session.savedOnDevice,
        ),
      );
    } on ApiException catch (error) {
      if (error.endsSession) await onSessionError(session, error);
    } finally {
      _reloadingUser = false;
    }
  }

  Future<bool> _signOut({
    required bool force,
    ApiException? reason,
    String? farewell,
  }) async {
    _operation++;
    _loggingOut = true;
    notifyListeners();

    final deleted = await _tryDelete();
    if (!deleted && force) _cleanUpLater();
    _loggingOut = false;
    final signedOut = deleted || force;
    _setState(
      signedOut ? AuthSignedOut(reason: reason, farewell: farewell) : _state,
    );
    return signedOut;
  }

  /// Runs storage work one at a time, so that a slow delete can never erase a
  /// token that was written after it.
  Future<T> _inOrder<T>(Future<T> Function() work) {
    final result = _storageQueue.then((_) => work());
    _storageQueue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _storageQueue = Future.value();

  /// Returns false when a token may still be on the device. [when] is checked
  /// at the last moment; if it no longer holds, nothing is deleted.
  Future<bool> _tryDelete({bool Function()? when}) => _inOrder(() async {
    if (when != null && !when()) return true;
    try {
      await _tokenStore.delete();
      _hasOldToken = false;
      return true;
    } catch (error, stack) {
      logUnexpected(error, stack, during: 'while erasing the saved login');
      return false;
    }
  });

  static const cleanUpInterval = Duration(seconds: 15);

  /// True while a token of an earlier login may still be on the device.
  bool _hasOldToken = false;
  Timer? _cleanUpTimer;

  /// Keeps trying to erase the old token, until that works or a newer token
  /// has replaced it.
  void _cleanUpLater() {
    if (_disposed) return;
    _hasOldToken = true;
    _cleanUpTimer?.cancel();
    _cleanUpTimer = Timer(cleanUpInterval, () async {
      if (!await _tryDelete(when: () => _hasOldToken)) _cleanUpLater();
    });
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _cleanUpTimer?.cancel();
    super.dispose();
  }
}
