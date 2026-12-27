import '../api/api_exception.dart';
import '../api/appointments_api.dart';
import '../logic/load_controller.dart';
import '../models/appointment.dart';
import 'customer_data.dart';

class AppointmentsController extends LoadController<AppointmentList> {
  AppointmentsController(this._data);

  final CustomerData _data;

  @override
  Future<AppointmentList> fetch() async {
    final list = await _data.appointmentsApi.list();
    _data.attempts.finishListed(list.upcoming);
    return list;
  }
}

/// One appointment, which can be moved and cancelled.
class AppointmentController extends LoadController<Appointment> {
  AppointmentController(this._api, this._id);

  final AppointmentsApi _api;
  final String _id;

  @override
  Future<Appointment> fetch() => _api.appointment(_id);

  Future<void> cancel() => _change(
    () => _api.cancel(_id),
    isDone: (now) => now.status == AppointmentStatus.cancelled,
  );

  /// [staffId] is null for anyone.
  Future<void> move({required String? staffId, required DateTime startsAt}) =>
      _change(
        () => _api.move(_id, staffId: staffId, startsAt: startsAt),
        isDone: (now) =>
            now.status == AppointmentStatus.booked &&
            now.startsAt == startsAt &&
            (staffId ?? now.staff.id) == now.staff.id,
      );

  /// After a lost answer, the appointment itself shows whether it worked.
  /// Sending the same change again is always safe.
  Future<void> _change(
    Future<Appointment> Function() send, {
    required bool Function(Appointment now) isDone,
  }) async {
    try {
      apply(await send());
    } on ApiException catch (error) {
      if (error.isGone && !await refresh()) fail(lastError ?? error);
      if (!error.isUncertain) rethrow;
      final checked = await refreshAfter(error);
      if (checked && isDone(value!)) return;
      // What is on screen may not be true any more, so stop showing it.
      if (!checked) fail(lastError ?? error);
      throw UnconfirmedException(error, checked: checked);
    }
  }
}
