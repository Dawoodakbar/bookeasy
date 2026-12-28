import '../api/api_error_code.dart';
import '../api/api_exception.dart';
import '../api/business_api.dart';
import '../api/calendar_api.dart';
import '../api/practices_api.dart';
import '../api/session_client.dart';
import '../api/stats_api.dart';
import '../booking/customer_data.dart';
import '../logic/load_controller.dart';
import '../models/business.dart';
import '../models/days_off.dart';
import '../models/service.dart';
import '../models/staff_member.dart';
import '../models/work_period.dart';
import 'calendar_controllers.dart';
import 'stats_controller.dart';

/// Everything the owner area needs for one login. It is thrown away when the
/// session ends, so nothing carries over to the next user.
class OwnerControllers {
  OwnerControllers(this._client);

  final SessionClient _client;

  late final SessionClient _ownerClient = _client.reportingTo((error) {
    if (error.code == ApiErrorCode.businessNotSetUp) business.markNotSetUp();
  });
  late final BusinessApi _api = BusinessApi(_ownerClient);
  late final calendarApi = CalendarApi(_ownerClient);
  late final calendar = CalendarController(calendarApi);
  late final stats = StatsController(StatsApi(_ownerClient));

  /// Of bookings for guests.
  final attempts = BookingAttempts();

  /// For what customers can book, and the preview of their page.
  late final practicesApi = PracticesApi(_client);

  late final BusinessController business = BusinessController(_api);
  late final timezones = TimezonesController(_api);

  // Any of these can change whether customers can find the practice.
  late final services = ServicesController(
    _api,
    onChanged: business.recheckAfterChange,
  );
  late final staff = StaffController(
    _api,
    onChanged: business.recheckAfterChange,
  );

  /// The caller disposes these two.
  WorkingHoursController workingHoursOf(String staffId) =>
      WorkingHoursController(
        _api,
        staffId,
        onChanged: business.recheckAfterChange,
      );
  DaysOffController daysOffOf(String staffId) =>
      DaysOffController(_api, staffId);

  void dispose() {
    business.dispose();
    services.dispose();
    staff.dispose();
    timezones.dispose();
    calendar.dispose();
    stats.dispose();
  }
}

/// `Loaded(null)` means the owner has not set up a practice yet.
class BusinessController extends LoadController<Business?> {
  BusinessController(this._api);

  final BusinessApi _api;

  @override
  Future<Business?> fetch() async {
    try {
      return await _api.business();
    } on ApiException catch (error) {
      if (error.code == ApiErrorCode.businessNotSetUp) return null;
      rethrow;
    }
  }

  /// Any request can find out that there is no practice, which opens set up.
  void markNotSetUp() {
    if (value != null) apply(null);
  }

  /// Whether an earlier create may have been saved without an answer.
  bool _mayHaveCreated = false;

  /// Trying again is always safe, because a second practice is refused.
  Future<void> create(BusinessDetails details) async {
    final isRetry = _mayHaveCreated;
    try {
      apply(await _api.createBusiness(details));
    } on ApiException catch (error) {
      final exists = error.code == ApiErrorCode.businessExists;
      if (!exists && !error.isUncertain) rethrow;
      if (error.isUncertain) _mayHaveCreated = true;

      if (error.serverIsUnreachable) rethrow;

      Business? existing;
      try {
        existing = await fetch();
      } on ApiException {
        existing = null;
      }
      if (existing == null) rethrow;
      // After an earlier try it is ours, so give it the latest details.
      final outdated = isRetry && _detailsOf(existing) != details;
      apply(outdated ? await _api.updateBusiness(details) : existing);
    }
  }

  bool _mayBeOutdated = false;

  /// True after a change or a failed check, until the server has said again
  /// whether customers can find the practice.
  bool get mayBeOutdated => _mayBeOutdated;

  int _checks = 0;
  bool get checking => _checks > 0;

  Future<void> recheckAfterChange([ApiException? error]) async {
    _mayBeOutdated = true;
    await (error == null ? refresh() : refreshAfter(error));
  }

  @override
  Future<bool> refresh() async {
    _checks++;
    notifyListeners();
    final done = await super.refresh();
    _checks--;
    if (done) _mayBeOutdated = false;
    if (refreshError != null) _mayBeOutdated = true;
    notifyListeners();
    return done;
  }

  /// The answer to a save also says whether customers can find the practice.
  @override
  void apply(Business? value) {
    _mayBeOutdated = false;
    super.apply(value);
  }

  static BusinessDetails _detailsOf(Business business) => (
    name: business.name,
    address: business.address,
    timezone: business.timezone,
    currency: business.currency,
  );

  Future<void> update(BusinessDetails details) async {
    try {
      apply(await _api.updateBusiness(details));
    } on ApiException catch (error) {
      if (error.isUncertain) await recheckAfterChange(error);
      rethrow;
    }
  }
}

class TimezonesController extends LoadController<List<String>> {
  TimezonesController(this._api);

  final BusinessApi _api;

  @override
  Future<List<String>> fetch() => _api.timezones();
}

int _compareNames(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

class ServicesController extends ListController<Service> {
  ServicesController(this._api, {super.onChanged});

  final BusinessApi _api;

  @override
  Future<List<Service>> fetch() => _api.services();

  @override
  String idOf(Service item) => item.id;

  @override
  int compare(Service a, Service b) => _compareNames(a.name, b.name);

  Future<Service> create(
    ServiceDetails details, {
    CreateAttempt<ServiceDetails>? attempt,
  }) => createItem(
    attempt ?? CreateAttempt(),
    details,
    send: () => _api.createService(details),
    isSame: (service, details) =>
        service.name == details.name &&
        service.durationMin == details.durationMin &&
        service.priceCents == details.priceCents,
    replace: (id) => updateItem(() => _api.updateService(id, details)),
  );

  /// Leaves out services that were removed. When some are not in the list, the
  /// list may just be old, so it is loaded again before anything is dropped.
  Future<Set<String>> keepActive(Set<String> ids) async {
    Set<String> active() => {...?value?.map(idOf)};
    if (!active().containsAll(ids) && !await refresh()) {
      throw NotSentException(lastError);
    }
    return ids.intersection(active());
  }

  Future<void> update(String id, ServiceDetails details) =>
      updateItem(() => _api.updateService(id, details));

  Future<void> remove(String id) =>
      removeItem(id, () => _api.deleteService(id));
}

class StaffController extends ListController<StaffMember> {
  StaffController(this._api, {super.onChanged});

  final BusinessApi _api;

  @override
  Future<List<StaffMember>> fetch() => _api.staff();

  @override
  String idOf(StaffMember item) => item.id;

  @override
  int compare(StaffMember a, StaffMember b) => _compareNames(a.name, b.name);

  StaffMember? byId(String id) =>
      value?.where((member) => member.id == id).firstOrNull;

  Future<StaffMember> create(
    StaffDetails details, {
    CreateAttempt<StaffDetails>? attempt,
  }) => createItem(
    attempt ?? CreateAttempt(),
    details,
    send: () => _api.createStaff(details),
    isSame: (member, details) =>
        member.name == details.name &&
        member.serviceIds.length == details.serviceIds.length &&
        member.serviceIds.containsAll(details.serviceIds),
    replace: (id) => updateItem(() => _api.updateStaff(id, details)),
  );

  Future<void> update(String id, StaffDetails details) =>
      updateItem(() => _api.updateStaff(id, details));

  Future<void> remove(String id) => removeItem(id, () => _api.deleteStaff(id));
}

class WorkingHoursController extends LoadController<List<WorkPeriod>> {
  WorkingHoursController(this._api, this._staffId, {this.onChanged});

  final ChangeCallback? onChanged;

  final BusinessApi _api;
  final String _staffId;

  @override
  Future<List<WorkPeriod>> fetch() => _api.workingHours(_staffId);

  /// Replaces the whole week.
  Future<void> save(List<WorkPeriod> periods) => reportChange(() async {
    try {
      apply(await _api.saveWorkingHours(_staffId, periods));
    } on ApiException catch (error) {
      if (error.isUncertain) await refreshAfter(error);
      rethrow;
    }
  }, onChanged);
}

class DaysOffController extends ListController<DaysOff> {
  DaysOffController(this._api, this._staffId);

  final BusinessApi _api;
  final String _staffId;

  @override
  Future<List<DaysOff>> fetch() => _api.daysOff(_staffId);

  @override
  String idOf(DaysOff item) => item.id;

  @override
  int compare(DaysOff a, DaysOff b) => a.startDate.compareTo(b.startDate);

  Future<DaysOff> create(
    DaysOffDetails details, {
    CreateAttempt<DaysOffDetails>? attempt,
  }) => createItem(
    attempt ?? CreateAttempt(),
    details,
    send: () => _api.createDaysOff(_staffId, details),
    isSame: (daysOff, details) =>
        daysOff.startDate == details.start && daysOff.endDate == details.end,
    // Days off cannot be changed, only removed and added again.
    replace: (id) async {
      await remove(id);
      return null;
    },
  );

  Future<void> remove(String id) =>
      removeItem(id, () => _api.deleteDaysOff(_staffId, id));
}

/// The next thing to do before customers can find the practice.
enum SetUpStep { service, staffForService, workingHours }

/// Only for a practice that is not bookable. The first two steps can be seen in
/// the lists; when both are done, the working hours must be missing.
SetUpStep nextSetUpStep(List<Service> services, List<StaffMember> staff) {
  if (services.isEmpty) return SetUpStep.service;
  final offered = {for (final member in staff) ...member.serviceIds};
  return services.any((service) => offered.contains(service.id))
      ? SetUpStep.workingHours
      : SetUpStep.staffForService;
}
