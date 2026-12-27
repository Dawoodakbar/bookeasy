import 'dart:async';
import 'dart:convert';

import 'package:bookeasy/api/api_error_code.dart';
import 'package:bookeasy/api/api_exception.dart';
import 'package:bookeasy/api/business_api.dart';
import 'package:bookeasy/api/session_client.dart';
import 'package:bookeasy/auth/auth_controller.dart';
import 'package:bookeasy/business/business_controllers.dart';
import 'package:bookeasy/logic/load_controller.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:bookeasy/models/work_period.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/fake_backend.dart';
import 'support/fake_business.dart';

const email = 'sara@example.com';
const cleaning = (name: 'Cleaning', durationMin: 30, priceCents: 4999);

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;
  late OwnerControllers owner;
  late int unauthorized;

  setUp(() {
    backend = FakeBackend()..addUser(role: 'owner');
    practice = backend.businessOf(email)..setUp();
    unauthorized = 0;
    owner = OwnerControllers(
      SessionClient(
        backend.client,
        token: FakeBackend.tokenFor(email),
        onError: (error) => unauthorized += error.endsSession ? 1 : 0,
      ),
    );
  });

  bool isPost(http.Request request) => request.method == 'POST';
  Matcher unconfirmed({required bool checked}) => throwsA(
    isA<UnconfirmedException>().having(
      (error) => error.checked,
      'checked',
      checked,
    ),
  );

  test('requests match docs/api.md', () async {
    await owner.services.load();
    final service = await owner.services.create(cleaning);
    await owner.services.update(service.id, cleaning);
    await owner.staff.load();
    final member = await owner.staff.create((
      name: 'Dr. Sara',
      serviceIds: {service.id},
    ));
    await owner.staff.update(member.id, (name: 'Dr. S', serviceIds: {}));
    final hours = owner.workingHoursOf(member.id);
    await hours.save([const WorkPeriod(weekday: 1, start: 540, end: 1020)]);
    final daysOff = owner.daysOffOf(member.id);
    await daysOff.load();
    final off = await daysOff.create((
      start: PlainDate.parse('2027-01-04'),
      end: PlainDate.parse('2027-01-08'),
    ));
    await daysOff.remove(off.id);
    await owner.staff.remove(member.id);
    await owner.services.remove(service.id);

    backend.forgetRechecks();
    final staffPath = '/business/staff/${member.id}';
    expect(backend.log, [
      'GET /business/services',
      'POST /business/services',
      'PUT /business/services/${service.id}',
      'GET /business/staff',
      'POST /business/staff',
      'PUT $staffPath',
      'PUT $staffPath/working-hours',
      'GET $staffPath/time-off',
      'POST $staffPath/time-off',
      'DELETE $staffPath/time-off/${off.id}',
      'DELETE $staffPath',
      'DELETE /business/services/${service.id}',
    ]);
    Object? body(int i) => jsonDecode(backend.requests[i].body);
    const serviceBody = {
      'name': 'Cleaning',
      'durationMin': 30,
      'priceCents': 4999,
    };
    expect(body(1), serviceBody);
    expect(body(2), serviceBody);
    expect(body(4), {
      'name': 'Dr. Sara',
      'serviceIds': [service.id],
    });
    expect(body(6), {
      'workingHours': [
        {'weekday': 1, 'startTime': '09:00', 'endTime': '17:00'},
      ],
    });
    expect(body(8), {'startDate': '2027-01-04', 'endDate': '2027-01-08'});
    expect(backend.requests.last.headers, isNot(contains('Content-Type')));
  });

  test('no practice yet is a normal answer, not an error', () async {
    practice.details = null;
    await owner.business.load();
    expect(owner.business.state, isA<Loaded>());
    expect(owner.business.value, isNull);
  });

  test('a lost answer after creating the practice opens it', () async {
    practice.details = null;
    await owner.business.load();
    backend.loseAnswer = isPost;
    await owner.business.create((
      name: 'A',
      address: 'B',
      timezone: 'Asia/Karachi',
      currency: 'PKR',
    ));
    expect(owner.business.value!.name, 'A');
  });

  test('a practice made on another device is opened', () async {
    practice.details = null;
    await owner.business.load();
    practice.setUp(name: 'Other device');
    await owner.business.create((
      name: 'A',
      address: 'B',
      timezone: 'Asia/Karachi',
      currency: 'PKR',
    ));
    expect(owner.business.value!.name, 'Other device');
  });

  group('creating with a lost answer', () {
    test('finds the item when it was saved', () async {
      await owner.services.load();
      backend.loseAnswer = isPost;
      final service = await owner.services.create(cleaning);
      expect(service.id, practice.services.single['id']);
      expect(owner.services.value, hasLength(1));
    });

    test('does not mistake an older twin for it', () async {
      practice.addService('Cleaning', cents: 4999);
      await owner.services.load();
      backend.intercept = (request) =>
          isPost(request) ? http.Response('Bad gateway', 502) : null;
      await expectLater(
        owner.services.create(cleaning),
        unconfirmed(checked: true),
      );
    });

    test('asks nothing more when the server cannot be reached', () async {
      await owner.business.load();
      await owner.services.load();
      final id = practice.addService('Cleaning', cents: 4999);
      final hours = owner.workingHoursOf(practice.addStaff('Dr. Sara'));
      await hours.load();
      final changes = <String, Future<Object?> Function()>{
        'create': () => owner.services.create(cleaning),
        'update': () => owner.services.update(id, cleaning),
        'remove': () => owner.services.remove(id),
        'hours': () => hours.save(const []),
        'practice': () => owner.business.update((
          name: 'A',
          address: 'B',
          timezone: 'Asia/Karachi',
          currency: 'PKR',
        )),
      };
      for (final MapEntry(key: name, value: change) in changes.entries) {
        backend.offline = false;
        await owner.business.refresh();
        await owner.services.refresh();
        expect(owner.business.mayBeOutdated, isFalse);
        backend
          ..offline = true
          ..requests.clear();
        await expectLater(
          change(),
          throwsA(
            isA<ApiException>().having((e) => e.isUncertain, 'unclear', true),
          ),
        );
        await pumpEventQueue();
        expect(backend.requests, hasLength(1), reason: name);
        expect(owner.business.mayBeOutdated, isTrue, reason: name);
      }
    });

    test('setting up asks nothing more either', () async {
      practice.details = null;
      await owner.business.load();
      backend
        ..offline = true
        ..requests.clear();
      await expectLater(
        owner.business.create((
          name: 'A',
          address: 'B',
          timezone: 'Asia/Karachi',
          currency: 'PKR',
        )),
        throwsA(isA<ApiException>()),
      );
      expect(backend.requests, hasLength(1));
    });

    test('says so when the list cannot be checked', () async {
      await owner.services.load();
      backend.offline = true;
      await expectLater(
        owner.services.create(cleaning),
        unconfirmed(checked: false),
      );
      expect(owner.services.state, isA<LoadFailed>());
    });
  });

  group('saving again after a lost answer', () {
    http.Response? lost(http.Request request) =>
        isPost(request) ? http.Response('Bad gateway', 502) : null;
    const changed = (name: 'Cleaning', durationMin: 45, priceCents: 4999);
    late CreateAttempt<ServiceDetails> attempt;

    /// The first try fails, and the list does not have the item yet.
    Future<void> firstTry() async {
      attempt = CreateAttempt();
      await owner.services.load();
      backend.intercept = lost;
      await expectLater(
        owner.services.create(cleaning, attempt: attempt),
        unconfirmed(checked: true),
      );
      backend.intercept = null;
      backend.requests.clear();
    }

    test('uses the item that arrived late', () async {
      await firstTry();
      final id = practice.addService('Cleaning', cents: 4999);
      final service = await owner.services.create(cleaning, attempt: attempt);
      expect(service.id, id);
      backend.forgetRechecks();
      expect(backend.log, ['GET /business/services']);
    });

    test('updates it when the details changed', () async {
      await firstTry();
      final id = practice.addService('Cleaning', cents: 4999);
      final service = await owner.services.create(changed, attempt: attempt);
      expect(service.id, id);
      backend.forgetRechecks();
      expect(backend.log, [
        'GET /business/services',
        'PUT /business/services/$id',
      ]);
      expect(practice.services.single['durationMin'], 45);
    });

    test('an update without an answer is repeated, not a create', () async {
      await firstTry();
      final id = practice.addService('Cleaning', cents: 4999);
      backend.loseAnswer = (request) => request.method == 'PUT';
      await expectLater(
        owner.services.create(changed, attempt: attempt),
        throwsA(isA<ApiException>()),
      );
      backend.loseAnswer = null;
      final service = await owner.services.create(changed, attempt: attempt);
      expect(service.id, id);
      expect(practice.services, hasLength(1));
    });

    test('sends it again only when it is still missing', () async {
      await firstTry();
      await owner.services.create(cleaning, attempt: attempt);
      backend.forgetRechecks();
      expect(backend.log, [
        'GET /business/services',
        'POST /business/services',
      ]);
      expect(practice.services, hasLength(1));
    });

    test('sends nothing while the list cannot be loaded', () async {
      await firstTry();
      backend.offline = true;
      for (var i = 0; i < 2; i++) {
        await expectLater(
          owner.services.create(cleaning, attempt: attempt),
          unconfirmed(checked: false),
        );
      }
      expect(backend.requests.where(isPost), isEmpty);
    });

    test('finds a first try that could not be checked', () async {
      practice.addService('Cleaning', cents: 4999); // An older twin.
      attempt = CreateAttempt();
      await owner.services.load();
      backend.loseAnswer = (_) => true;
      await expectLater(
        owner.services.create(cleaning, attempt: attempt),
        unconfirmed(checked: false),
      );
      backend.loseAnswer = null;
      final service = await owner.services.create(cleaning, attempt: attempt);
      expect(practice.services, hasLength(2));
      expect(service.id, practice.services.last['id']);
    });

    test('days off are replaced, because they cannot be edited', () async {
      final daysOff = owner.daysOffOf(practice.addStaff('Dr. Sara'));
      await daysOff.load();
      final attempt = CreateAttempt<DaysOffDetails>();
      final day = PlainDate.parse('2027-01-04');
      backend.loseAnswer = (_) => true;
      await expectLater(
        daysOff.create((start: day, end: day), attempt: attempt),
        unconfirmed(checked: false),
      );
      backend.loseAnswer = null;
      await daysOff.create((start: day, end: day.addDays(1)), attempt: attempt);
      final saved = practice.daysOff.values.single.single;
      expect(saved['endDate'], '2027-01-05');
    });

    test('the practice gets the latest details', () async {
      practice.details = null;
      await owner.business.load();
      BusinessDetails named(String name) =>
          (name: name, address: 'B', timezone: 'Asia/Karachi', currency: 'PKR');
      backend.loseAnswer = (_) => true;
      await expectLater(
        owner.business.create(named('First')),
        throwsA(isA<ApiException>()),
      );
      backend.loseAnswer = null;
      await owner.business.create(named('Second'));
      expect(owner.business.value!.name, 'Second');
      expect(practice.details!['name'], 'Second');
    });
  });

  test('a create without a known list loads it first or stops', () async {
    practice.addService('Cleaning', cents: 4999);
    backend.offline = true;
    await expectLater(
      owner.services.create(cleaning),
      throwsA(isA<NotSentException>()),
    );
    expect(backend.requests.where(isPost), isEmpty);

    backend.offline = false;
    backend.intercept = (request) =>
        isPost(request) ? http.Response('Bad gateway', 502) : null;
    await expectLater(
      owner.services.create(cleaning),
      unconfirmed(checked: true),
      reason: 'the older twin is not new',
    );
  });

  test('services are dropped only after checking a fresh list', () async {
    final old = practice.addService('Old');
    await owner.services.load();
    final added = practice.addService('Added elsewhere');
    practice.services.removeWhere((service) => service['id'] == old);

    backend.offline = true;
    await expectLater(
      owner.services.keepActive({old, added}),
      throwsA(isA<NotSentException>()),
    );
    backend.offline = false;
    expect(await owner.services.keepActive({old, added}), {added});
  });

  test('a refused create does not load the list again', () async {
    await owner.services.load();
    backend.forced = FakeBackend.error(400, 'INVALID_INPUT');
    await expectLater(
      owner.services.create(cleaning),
      throwsA(isNot(isA<UnconfirmedException>())),
    );
    expect(backend.requests, hasLength(2));
  });

  test('removing something already gone works', () async {
    final id = practice.addService('Old');
    await owner.services.load();
    practice.services.clear();
    await owner.services.remove(id);
    expect(owner.services.value, isEmpty);
  });

  test('removing with a lost answer checks the list', () async {
    final id = practice.addService('Old');
    await owner.services.load();
    backend.loseAnswer = (request) => request.method == 'DELETE';
    await owner.services.remove(id);
    expect(owner.services.value, isEmpty);
  });

  test('lists stay sorted by name', () async {
    practice.addService('Filling');
    await owner.services.load();
    await owner.services.create(cleaning);
    await owner.services.create((
      name: 'braces',
      durationMin: 60,
      priceCents: 1,
    ));
    expect(
      [for (final service in owner.services.value!) service.name],
      ['braces', 'Cleaning', 'Filling'],
    );
  });

  test('a late refresh does not undo a newer change', () async {
    await owner.services.load();
    final hold = backend.hold = Completer<void>();
    final snapshot = FakeBackend.json(200, {'services': <Object>[]});
    backend.intercept = (request) => request.method == 'GET' ? snapshot : null;
    final refreshing = owner.services.refresh();
    await pumpEventQueue();
    backend.hold = null;
    await owner.services.create(cleaning);
    hold.complete();
    await refreshing;
    expect(owner.services.value, hasLength(1));
  });

  test('a failed refresh keeps the old list', () async {
    practice.addService('Cleaning');
    await owner.services.load();
    backend.offline = true;
    expect(await owner.services.refresh(), isFalse);
    expect(owner.services.value, hasLength(1));
  });

  test('late answers after the session ended are harmless', () async {
    final hold = backend.hold = Completer<void>();
    final loading = owner.services.load();
    await pumpEventQueue();
    owner.dispose();
    hold.complete();
    await loading;
  });

  test('every 401 is reported', () async {
    backend.forced = FakeBackend.error(401, 'SESSION_EXPIRED');
    await owner.services.load();
    expect(unauthorized, 1);
  });

  test('an old session cannot end a newer one', () async {
    final store = FakeTokenStore();
    final auth = controllerFor(backend, store);
    await auth.logIn(email: email, password: 'password1');
    final old = auth.state as AuthSignedIn;
    await auth.logOut();
    await auth.logIn(email: email, password: 'password1');
    final current = auth.state;

    const expired = ApiException(
      ApiErrorKind.rejected,
      status: 401,
      code: ApiErrorCode.sessionExpired,
    );
    await auth.onSessionError(old, expired);
    expect(auth.state, same(current));
    expect(store.token, isNotNull);

    await auth.onSessionError(current as AuthSignedIn, expired);
    expect((auth.state as AuthSignedOut).reason, same(expired));
    expect(store.token, isNull);
  });

  test('nothing is checked again after logging out', () async {
    await owner.business.load();
    await owner.services.load();
    final hold = backend.hold = Completer<void>();
    final created = owner.services.create(cleaning);
    owner.dispose();
    hold.complete();
    await created;
    await pumpEventQueue();
    expect(backend.log.last, 'POST /business/services');
  });
}
