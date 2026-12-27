import '../models/business.dart';
import '../models/days_off.dart';
import '../models/plain_date.dart';
import '../models/service.dart';
import '../models/staff_member.dart';
import '../models/work_period.dart';
import 'api_client.dart';
import 'session_client.dart';

typedef BusinessDetails = ({
  String name,
  String address,
  String timezone,
  String currency,
});
typedef ServiceDetails = ({String name, int durationMin, int priceCents});
typedef DaysOffDetails = ({PlainDate start, PlainDate end});
typedef StaffDetails = ({String name, Set<String> serviceIds});

/// Feature 2 (business setup) in docs/api.md.
class BusinessApi {
  const BusinessApi(this._client);

  final SessionClient _client;

  Future<List<String>> timezones() async => parseJsonList(
    (await _client.get('/timezones'))['timezones'],
    (json) => json is String ? json : throw const FormatException('timezone'),
  );

  // The practice

  Future<Business> business() async =>
      _business(await _client.get('/business'));

  Future<Business> createBusiness(BusinessDetails details) async =>
      _business(await _client.post('/business', _businessBody(details)));

  Future<Business> updateBusiness(BusinessDetails details) async =>
      _business(await _client.put('/business', _businessBody(details)));

  static Business _business(Map<String, dynamic> json) =>
      parseJson(json['business'], Business.fromJson);

  static Map<String, Object?> _businessBody(BusinessDetails details) => {
    'name': details.name,
    'address': details.address,
    'timezone': details.timezone,
    'currency': details.currency,
  };

  // Services

  static const _services = '/business/services';

  Future<List<Service>> services() async => parseJsonList(
    (await _client.get(_services))['services'],
    Service.fromJson,
  );

  Future<Service> createService(ServiceDetails details) async =>
      _service(await _client.post(_services, _serviceBody(details)));

  Future<Service> updateService(String id, ServiceDetails details) async =>
      _service(await _client.put(_path(_services, id), _serviceBody(details)));

  Future<void> deleteService(String id) => _client.delete(_path(_services, id));

  static Service _service(Map<String, dynamic> json) =>
      parseJson(json['service'], Service.fromJson);

  static Map<String, Object?> _serviceBody(ServiceDetails details) => {
    'name': details.name,
    'durationMin': details.durationMin,
    'priceCents': details.priceCents,
  };

  // Staff

  static const _staff = '/business/staff';

  Future<List<StaffMember>> staff() async =>
      parseJsonList((await _client.get(_staff))['staff'], StaffMember.fromJson);

  Future<StaffMember> createStaff(StaffDetails details) async =>
      _staffMember(await _client.post(_staff, _staffBody(details)));

  Future<StaffMember> updateStaff(String id, StaffDetails details) async =>
      _staffMember(await _client.put(_path(_staff, id), _staffBody(details)));

  Future<void> deleteStaff(String id) => _client.delete(_path(_staff, id));

  static StaffMember _staffMember(Map<String, dynamic> json) =>
      parseJson(json['staffMember'], StaffMember.fromJson);

  static Map<String, Object?> _staffBody(StaffDetails details) => {
    'name': details.name,
    'serviceIds': [...details.serviceIds],
  };

  // Working hours

  Future<List<WorkPeriod>> workingHours(String staffId) async =>
      _periods(await _client.get(_hoursPath(staffId)));

  Future<List<WorkPeriod>> saveWorkingHours(
    String staffId,
    List<WorkPeriod> periods,
  ) async => _periods(
    await _client.put(_hoursPath(staffId), {
      'workingHours': [for (final period in periods) period.toJson()],
    }),
  );

  static String _hoursPath(String staffId) =>
      '${_path(_staff, staffId)}/working-hours';

  static List<WorkPeriod> _periods(Map<String, dynamic> json) =>
      parseJsonList(json['workingHours'], WorkPeriod.fromJson);

  // Days off

  Future<List<DaysOff>> daysOff(String staffId) async => parseJsonList(
    (await _client.get(_daysOffPath(staffId)))['timeOff'],
    DaysOff.fromJson,
  );

  Future<DaysOff> createDaysOff(String staffId, DaysOffDetails details) async =>
      parseJson(
        await _client.post(_daysOffPath(staffId), {
          'startDate': '${details.start}',
          'endDate': '${details.end}',
        }),
        (json) => switch (json) {
          {'daysOff': final daysOff, 'appointmentCount': final int count} =>
            DaysOff.fromJson(daysOff, appointmentCount: count),
          _ => throw const FormatException('Invalid days off'),
        },
      );

  Future<void> deleteDaysOff(String staffId, String id) =>
      _client.delete(_path(_daysOffPath(staffId), id));

  static String _daysOffPath(String staffId) =>
      '${_path(_staff, staffId)}/time-off';

  static String _path(String parent, String id) =>
      '$parent/${Uri.encodeComponent(id)}';
}
