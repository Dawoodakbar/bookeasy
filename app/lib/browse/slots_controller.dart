import 'package:flutter/foundation.dart';

import '../api/api_error_code.dart';
import '../api/api_exception.dart';
import '../api/appointments_api.dart';
import '../api/calendar_api.dart';
import '../api/practices_api.dart';
import '../logic/load_controller.dart';
import '../models/appointment.dart';
import '../models/plain_date.dart';
import '../models/practice.dart';
import '../models/service.dart';
import '../models/slot.dart';
import '../models/staff_member.dart';

/// What the free times are for.
abstract class SlotDetails {
  const SlotDetails();

  String get timezone;
  String get serviceName;
  int get durationMin;

  /// Null for anyone.
  String? get staffName;

  /// Whether times loaded for [other] are also right for this.
  bool hasSameTimesAs(SlotDetails other) =>
      durationMin == other.durationMin && timezone == other.timezone;
}

/// A new appointment, as the practice offers it now.
class BookingDetails extends SlotDetails {
  const BookingDetails({
    required this.practice,
    required this.service,
    required this.member,
  });

  /// Takes the service and staff member out of [practice]. Throws the same
  /// error as the server when one is not on it.
  factory BookingDetails.of(
    Practice practice, {
    required String serviceId,
    required String? staffId,
  }) {
    final service = practice.services
        .where((service) => service.id == serviceId)
        .firstOrNull;
    final member = practice.staff
        .where((member) => member.id == staffId)
        .firstOrNull;
    if (service == null || (staffId != null && member == null)) {
      throw ApiException(
        ApiErrorKind.rejected,
        status: 404,
        code: service == null
            ? ApiErrorCode.serviceNotFound
            : ApiErrorCode.staffNotFound,
      );
    }
    return BookingDetails(practice: practice, service: service, member: member);
  }

  final Practice practice;
  final Service service;

  /// Null for anyone.
  final StaffMember? member;

  @override
  String get timezone => practice.timezone;
  @override
  String get serviceName => service.name;
  @override
  int get durationMin => service.durationMin;
  @override
  String? get staffName => member?.name;
}

/// Another time for an appointment.
class MoveDetails extends SlotDetails {
  const MoveDetails(this.appointment, {required this.staffName});

  final BookedTime appointment;

  @override
  final String? staffName;
  @override
  String get timezone => appointment.timezone;
  @override
  String get serviceName => appointment.service.name;
  @override
  int get durationMin => appointment.durationMin;
}

/// Free times with the details they belong to, so that the length and price on
/// screen are never older than the times.
class Availability<D extends SlotDetails> {
  const Availability(this.details, this.range);

  final D details;
  final SlotRange range;
}

/// The free times for one service, shown a week at a time.
///
/// Days are loaded in ranges of [rangeDays]. More are loaded when the shown
/// week needs them, or to find the next day with times when the chosen day has
/// none.
abstract class SlotsController<D extends SlotDetails>
    extends LoadController<Availability<D>> {
  static const rangeDays = 14;

  @protected
  Future<D> fetchDetails();

  /// Loads [rangeDays] days. Null means from today at the practice.
  @protected
  Future<SlotRange> fetchSlots(PlainDate? from);

  PlainDate? _weekStart;
  PlainDate? _selected;

  /// Only the newest search for missing days may change anything.
  int _run = 0;

  /// The request for more days that is running now.
  ({PlainDate from, int operation})? _pending;

  /// The load or refresh that is running now.
  Future<bool>? _running;

  bool _loadingMore = false;
  bool get loadingMore => _loadingMore;

  /// Why more days could not be loaded. The loaded days still work.
  ApiException? _moreError;
  ApiException? get moreError => _moreError;

  /// Loads days together with the details as they are now.
  Future<Availability<D>> _availability(PlainDate? from) async {
    final details = fetchDetails();
    final slots = fetchSlots(from);
    await Future.wait([details, slots]);
    return Availability(await details, await slots);
  }

  @override
  Future<Availability<D>> fetch() => _availability(_weekStart);

  /// Loads everything the page needs before it replaces the old value, so
  /// that nothing on the page disappears for a moment.
  @override
  Future<Availability<D>> fetchAgain() async {
    final operation = this.operation;
    var result = await fetch();
    while (!isDisposed && operation == this.operation) {
      final missing = _firstMissing(result.range);
      if (missing == null) break;
      final more = _checked(await fetchSlots(missing), missing);
      result = Availability(result.details, result.range.mergedWith(more));
    }
    return result;
  }

  /// Without the day that was asked for, it would be requested without end.
  static SlotRange _checked(SlotRange range, PlainDate asked) =>
      range.days.containsKey(asked)
      ? range
      : throw const ApiException(ApiErrorKind.badResponse);

  /// Loads and refreshes never overlap: a second one waits for the first.
  Future<bool> _once(Future<bool> Function() work) => _running ??= () async {
    try {
      return await work();
    } finally {
      _running = null;
    }
  }();

  @override
  Future<void> load() async {
    await _once(() async {
      await super.load();
      return value != null;
    });
    await loadMissing();
  }

  /// Replaces everything that was loaded, because all of it may be old.
  @override
  Future<bool> refresh() async {
    final done = await _once(super.refresh);
    if (refreshError case final error?) {
      _stopLoadingMore(error);
    } else {
      await loadMissing();
    }
    return done;
  }

  /// A refresh ends an older request for more days. When the refresh fails,
  /// only the user tries again.
  void _stopLoadingMore(ApiException error) {
    final range = value?.range;
    if (range == null || _pending?.operation == operation) return;
    final isMissing = _firstMissing(range) != null;
    _setMore(loading: false, error: isMissing ? error : null);
  }

  // What is shown

  List<PlainDate> get week => switch ((value, _weekStart)) {
    (Availability(:final range), final start?) => _weekFrom(start, range),
    _ => const [],
  };

  static List<PlainDate> _weekFrom(PlainDate start, SlotRange range) => [
    for (var i = 0; i < 7; i++)
      if (!range.lastDate.isBefore(start.addDays(i))) start.addDays(i),
  ];

  bool get hasPreviousWeek => switch ((value, week)) {
    (Availability(:final range), [final first, ...]) => range.today.isBefore(
      first,
    ),
    _ => false,
  };

  bool get hasNextWeek => switch ((value, week)) {
    (Availability(:final range), [..., final last]) => last.isBefore(
      range.lastDate,
    ),
    _ => false,
  };

  /// Null until the shown week is loaded.
  PlainDate? get selected => _selected;

  /// Null while the day is not loaded.
  List<Slot>? slotsOn(PlainDate date) => value?.range.days[date];

  /// The first day after [selected] that has times, if it is known.
  PlainDate? get nextFreeDay => switch ((value, _selected)) {
    (Availability(:final range), final selected?) => _findNextFree(
      range,
      selected,
    ).found,
    _ => null,
  };

  /// Whether every day after [selected] is known to have no times.
  bool get nothingLater => switch ((value, _selected)) {
    (Availability(:final range), final selected?) =>
      _findNextFree(range, selected) == (found: null, missing: null),
    _ => false,
  };

  static ({PlainDate? found, PlainDate? missing}) _findNextFree(
    SlotRange range,
    PlainDate selected,
  ) {
    var date = selected.addDays(1);
    while (!range.lastDate.isBefore(date)) {
      final slots = range.days[date];
      if (slots == null) return (found: null, missing: date);
      if (slots.isNotEmpty) return (found: date, missing: null);
      date = date.addDays(1);
    }
    return (found: null, missing: null);
  }

  // What the user does

  void showPreviousWeek() => _showWeek(-7);
  void showNextWeek() => _showWeek(7);

  void _showWeek(int days) {
    final start = _weekStart;
    if (start == null || value == null) return;
    _weekStart = start.addDays(days);
    _selected = null;
    loadMissing();
  }

  void select(PlainDate date) {
    final range = value?.range;
    if (range == null) return;
    if (!week.contains(date)) _weekStart = _weekWith(date, range);
    _selected = date;
    loadMissing();
  }

  static PlainDate _weekWith(PlainDate date, SlotRange range) {
    final daysAhead = range.today.daysThrough(date) - 1;
    return range.today.addDays(daysAhead - daysAhead % 7);
  }

  /// Loads the days that are needed now, one range at a time.
  Future<void> loadMissing() async {
    int? run;
    while (true) {
      final range = value?.range;
      if (isDisposed || range == null) return;
      final (:start, :selected) = _settled(range);
      _weekStart = start;
      _selected = selected;
      final missing = _firstMissing(range);
      _setMore(loading: missing != null);

      final operation = this.operation;
      // Quick taps wait for the same answer. That run then goes on from here.
      if (missing != null &&
          _pending == (from: missing, operation: operation)) {
        return;
      }
      final isFirst = run == null;
      run ??= ++_run;
      _pending = null;
      if (missing == null) return;
      _pending = (from: missing, operation: operation);

      bool isOld() => isDisposed || run != _run || operation != this.operation;
      try {
        // The details may have changed since the other days were loaded.
        final newer = isFirst ? await _availability(missing) : null;
        final more = _checked(
          newer?.range ?? await fetchSlots(missing),
          missing,
        );
        if (isOld()) return;
        _pending = null;
        final old = value!;
        if (newer != null && !newer.details.hasSameTimesAs(old.details)) {
          await refresh();
          return;
        }
        amend(Availability((newer ?? old).details, old.range.mergedWith(more)));
      } catch (error, stack) {
        final failure = LoadController.failureOf(error, stack);
        if (isOld()) return;
        _pending = null;
        // The practice, service or staff member is gone, so all of it is.
        if (failure.isGone) return load();
        _setMore(loading: false, error: failure);
        return;
      }
    }
  }

  void _setMore({required bool loading, ApiException? error}) {
    _loadingMore = loading;
    _moreError = error;
    notifyListeners();
  }

  /// Keeps the week and day inside the days that can be booked, which move on
  /// at midnight, and chooses a day when none is chosen.
  ({PlainDate start, PlainDate? selected}) _settled(SlotRange range) {
    var start = _weekStart ?? range.today;
    if (start.isBefore(range.today)) start = range.today;
    if (range.lastDate.isBefore(start)) {
      start = _weekWith(range.lastDate, range);
    }

    final week = _weekFrom(start, range);
    var selected = week.contains(_selected) ? _selected : null;
    if (selected == null && week.every(range.days.containsKey)) {
      selected =
          week.where((date) => range.days[date]!.isNotEmpty).firstOrNull ??
          start;
    }
    return (start: start, selected: selected);
  }

  PlainDate? _firstMissing(SlotRange range) {
    final (:start, :selected) = _settled(range);
    for (final date in _weekFrom(start, range)) {
      if (!range.days.containsKey(date)) return date;
    }
    return range.days[selected]!.isEmpty
        ? _findNextFree(range, selected!).missing
        : null;
  }
}

/// Free times for a new appointment.
class BookingSlotsController extends SlotsController<BookingDetails> {
  BookingSlotsController(
    this._api, {
    required this._practiceId,
    required this._serviceId,
    required this._staffId,
  });

  final PracticesApi _api;
  final String _practiceId;
  final String _serviceId;

  /// Null for anyone.
  final String? _staffId;

  @override
  Future<BookingDetails> fetchDetails() async => BookingDetails.of(
    await _api.practice(_practiceId),
    serviceId: _serviceId,
    staffId: _staffId,
  );

  @override
  Future<SlotRange> fetchSlots(PlainDate? from) => _api.slots(
    practiceId: _practiceId,
    serviceId: _serviceId,
    staffId: _staffId,
    from: from,
    days: SlotsController.rangeDays,
  );
}

/// The same for a booking by the owner, who can also choose times that have
/// just begun.
class GuestSlotsController extends BookingSlotsController {
  GuestSlotsController(
    super._api,
    this._calendarApi, {
    required super.practiceId,
    required super.serviceId,
    required super.staffId,
  });

  final CalendarApi _calendarApi;

  @override
  Future<SlotRange> fetchSlots(PlainDate? from) => _calendarApi.newSlots(
    serviceId: _serviceId,
    staffId: _staffId,
    from: from,
    days: SlotsController.rangeDays,
  );
}

/// Free times for moving an appointment, with [_staff] or, when it is null,
/// with anyone.
class MoveSlotsController extends SlotsController<MoveDetails> {
  MoveSlotsController(this._api, this._appointmentId, this._staff);

  final AppointmentChanges _api;
  final String _appointmentId;
  final Named? _staff;

  @override
  Future<MoveDetails> fetchDetails() async => MoveDetails(
    await _api.appointment(_appointmentId),
    staffName: _staff?.name,
  );

  @override
  Future<SlotRange> fetchSlots(PlainDate? from) => _api.slots(
    _appointmentId,
    staffId: _staff?.id,
    from: from,
    days: SlotsController.rangeDays,
  );
}

enum DayPart {
  morning('Morning'),
  afternoon('Afternoon'),
  evening('Evening');

  const DayPart(this.label);
  final String label;

  static DayPart of(int minutes) => switch (minutes) {
    < 12 * 60 => morning,
    < 17 * 60 => afternoon,
    _ => evening,
  };
}

/// A slot, and whether it is the first or second time the clock shows this
/// time on the day. [repeat] is 0 on all normal days.
typedef ShownSlot = ({Slot slot, int repeat});

/// Splits a day into parts, keeping the order. When the clocks go back, the
/// same time comes twice, and both are numbered.
Map<DayPart, List<ShownSlot>> groupSlots(List<Slot> slots) {
  final total = <int, int>{};
  for (final slot in slots) {
    total.update(slot.startTime, (count) => count + 1, ifAbsent: () => 1);
  }
  final seen = <int, int>{};
  final groups = <DayPart, List<ShownSlot>>{};
  for (final slot in slots) {
    final time = slot.startTime;
    final number = seen[time] = (seen[time] ?? 0) + 1;
    groups.putIfAbsent(DayPart.of(time), () => []).add((
      slot: slot,
      repeat: total[time]! > 1 ? number : 0,
    ));
  }
  return groups;
}
