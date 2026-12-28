import '../api/calendar_api.dart';
import '../booking/appointment_controllers.dart';
import '../logic/load_controller.dart';
import '../models/appointment.dart';
import '../models/owner_appointment.dart';
import '../models/plain_date.dart';

/// The owner's calendar, one week at a time.
class CalendarController extends LoadController<CalendarWeek> {
  CalendarController(this._api);

  final CalendarApi _api;

  /// Today at the practice, also while another week is loading.
  PlainDate? _today;
  PlainDate? get today => _today;

  PlainDate? _selected;

  /// The chosen day. Null until the first answer says what day it is.
  PlainDate? get selected => _selected;

  /// Monday to Sunday, also while they are still loading.
  List<PlainDate> get week => switch (_selected?.monday) {
    final monday? => [for (var i = 0; i < 7; i++) monday.addDays(i)],
    null => const [],
  };

  bool _showsWeek = false;
  bool get showsWeek => _showsWeek;
  set showsWeek(bool value) {
    _showsWeek = value;
    notifyListeners();
  }

  String? _staffId;

  /// Only the appointments with this person are shown; null for everyone.
  String? get staffId => _staffId;
  set staffId(String? value) {
    _staffId = value;
    notifyListeners();
  }

  /// What is shown on [date], or null while it is not loaded.
  List<OwnerAppointment>? on(PlainDate date) => switch (value?.days[date]) {
    final all? when _staffId != null => [
      for (final appointment in all)
        if (appointment.staff.id == _staffId) appointment,
    ],
    final all => all,
  };

  @override
  Future<CalendarWeek> fetch() async {
    final week = await _api.week(_selected);
    _today = week.today;
    _selected ??= week.today;
    return week;
  }

  /// Opens [date], and loads its week when that is another one.
  void select(PlainDate date) {
    final isShown = week.contains(date);
    _selected = date;
    if (isShown) {
      notifyListeners();
    } else {
      load();
    }
  }

  /// Opens [date] for everyone, whatever was chosen before.
  void showDay(PlainDate date) {
    _showsWeek = false;
    _staffId = null;
    select(date);
  }

  /// Someone who looks at today keeps looking at today after midnight.
  @override
  Future<bool> refresh() async {
    final before = _today;
    final done = await super.refresh();
    final today = _today;
    if (today != null && today != before && _selected == before) select(today);
    return done;
  }
}

/// One appointment as the owner sees it.
class OwnerAppointmentController
    extends AppointmentController<OwnerAppointment> {
  OwnerAppointmentController(this._calendarApi, this._appointmentId)
    : super(_calendarApi, _appointmentId);

  final CalendarApi _calendarApi;
  final String _appointmentId;

  /// Completed or no-show, or booked to undo that.
  Future<void> mark(AppointmentStatus status) => change(
    () => _calendarApi.setStatus(_appointmentId, status),
    isDone: (now) => now.status == status,
  );
}
