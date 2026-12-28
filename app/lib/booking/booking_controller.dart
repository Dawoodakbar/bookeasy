import 'package:flutter/foundation.dart';

import '../api/api_error_code.dart';
import '../api/api_exception.dart';
import '../api/calendar_api.dart';
import '../api/practices_api.dart';
import '../browse/slots_controller.dart';
import '../models/appointment.dart';
import '../models/slot.dart';
import 'customer_data.dart';

/// One booking as it is sent: the choice, and the price and length on screen.
typedef BookingRequest = ({
  String requestId,
  BookingChoice choice,
  int priceCents,
  String currency,
  int durationMin,
});

/// Books one choice, and keeps the price and length on screen up to date.
class BookingController<A extends BookedTime> extends ChangeNotifier {
  BookingController(
    this._details,
    Slot slot, {
    required this._practicesApi,
    required this._attempts,
    required this._send,
    Guest? guest,
  }) : _choice = (
         practiceId: _details.practice.id,
         serviceId: _details.service.id,
         staffId: _details.member?.id,
         startsAt: slot.startsAt,
         guest: guest,
       );

  final PracticesApi _practicesApi;
  final BookingAttempts _attempts;
  final Future<A> Function(BookingRequest request) _send;
  final BookingChoice _choice;

  /// Kept here too, so that trying again on this page always sends the same.
  late final _requestId = _attempts.idFor(_choice);
  bool _disposed = false;

  /// What the user sees and agrees to.
  BookingDetails _details;
  BookingDetails get details => _details;

  /// Trying again after a lost answer is always safe. When the price or length
  /// has changed, the new one is in [details] before this throws.
  Future<A> book() async {
    final service = _details.service;
    try {
      final appointment = await _send((
        requestId: _requestId,
        choice: _choice,
        priceCents: service.priceCents,
        currency: _details.practice.currency,
        durationMin: service.durationMin,
      ));
      _attempts.finish(_choice);
      return appointment;
    } on ApiException catch (error) {
      if (error.code == ApiErrorCode.serviceChanged) await _loadDetails();
      rethrow;
    }
  }

  Future<void> _loadDetails() async {
    try {
      _details = BookingDetails.of(
        await _practicesApi.practice(_choice.practiceId),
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
