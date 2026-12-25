import '../api/api_exception.dart';
import '../api/business_api.dart';
import '../logic/load_controller.dart';
import '../models/business.dart';
import '../models/days_off.dart';
import '../models/service.dart';
import '../models/staff_member.dart';
import '../models/work_period.dart';

/// Everything the owner area needs for one login. It is thrown away when the
/// session ends, so nothing carries over to the next user.
class OwnerControllers {
  OwnerControllers(this._api)
    : business = BusinessController(_api),
      services = ServicesController(_api),
      staff = StaffController(_api),
      timezones = TimezonesController(_api);

  final BusinessApi _api;
  final BusinessController business;
  final ServicesController services;
  final StaffController staff;
  final TimezonesController timezones;

  /// The caller disposes these two.
  WorkingHoursController workingHoursOf(String staffId) =>
      WorkingHoursController(_api, staffId);
  DaysOffController daysOffOf(String staffId) =>
      DaysOffController(_api, staffId);

  void dispose() {
    business.dispose();
    services.dispose();
    staff.dispose();
    timezones.dispose();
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
      if (error.isNotFound) return null;
      rethrow;
    }
  }

  /// Whether an earlier create may have been saved without an answer.
  bool _mayHaveCreated = false;

  /// Trying again is always safe, because a second practice is refused.
  Future<void> create(BusinessDetails details) async {
    final isRetry = _mayHaveCreated;
    try {
      apply(await _api.createBusiness(details));
    } on ApiException catch (error) {
      final exists = error.code == 'BUSINESS_EXISTS';
      if (!exists && !error.isUncertain) rethrow;
      if (error.isUncertain) _mayHaveCreated = true;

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
      if (error.isUncertain) await refresh();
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
  ServicesController(this._api);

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
      throw const NotSentException();
    }
    return ids.intersection(active());
  }

  Future<void> update(String id, ServiceDetails details) =>
      updateItem(() => _api.updateService(id, details));

  Future<void> remove(String id) =>
      removeItem(id, () => _api.deleteService(id));
}

class StaffController extends ListController<StaffMember> {
  StaffController(this._api);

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
  WorkingHoursController(this._api, this._staffId);

  final BusinessApi _api;
  final String _staffId;

  @override
  Future<List<WorkPeriod>> fetch() => _api.workingHours(_staffId);

  /// Replaces the whole week.
  Future<void> save(List<WorkPeriod> periods) async {
    try {
      apply(await _api.saveWorkingHours(_staffId, periods));
    } on ApiException catch (error) {
      if (error.isUncertain) await refresh();
      rethrow;
    }
  }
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
