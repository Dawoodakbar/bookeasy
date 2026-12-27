import 'package:flutter/foundation.dart';

import '../api/api_error_code.dart';
import '../api/api_exception.dart';
import '../browse/slots_controller.dart';
import '../models/appointment.dart';
import '../models/slot.dart';
import 'customer_data.dart';

/// Books one choice, and keeps the price and length on screen up to date.
class BookingController extends ChangeNotifier {
  BookingController(this._data, this._details, Slot slot)
    : _choice = (
        practiceId: _details.practice.id,
        serviceId: _details.service.id,
        staffId: _details.member?.id,
        startsAt: slot.startsAt,
      );

  final CustomerData _data;
  final BookingChoice _choice;

  /// Kept here too, so that trying again on this page always sends the same.
  late final _requestId = _data.attempts.idFor(_choice);
  bool _disposed = false;

  /// What the customer sees and agrees to.
  BookingDetails _details;
  BookingDetails get details => _details;

  /// Trying again after a lost answer is always safe. When the price or length
  /// has changed, the new one is in [details] before this throws.
  Future<Appointment> book() async {
    final service = _details.service;
    try {
      final appointment = await _data.appointmentsApi.book(
        requestId: _requestId,
        practiceId: _choice.practiceId,
        serviceId: _choice.serviceId,
        staffId: _choice.staffId,
        startsAt: _choice.startsAt,
        priceCents: service.priceCents,
        currency: _details.practice.currency,
        durationMin: service.durationMin,
      );
      _data.attempts.finish(_choice);
      return appointment;
    } on ApiException catch (error) {
      if (error.code == ApiErrorCode.serviceChanged) await _loadDetails();
      rethrow;
    }
  }

  Future<void> _loadDetails() async {
    try {
      _details = BookingDetails.of(
        await _data.practicesApi.practice(_choice.practiceId),
        serviceId: _choice.serviceId,
        staffId: _choice.staffId,
      );
    } on ApiException catch (error) {
      if (error.isGone) rethrow;
      throw NotSentException(error);
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
