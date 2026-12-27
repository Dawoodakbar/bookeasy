import 'dart:async';

import 'package:bookeasy/api/api_client.dart';
import 'package:bookeasy/api/api_error_code.dart';
import 'package:bookeasy/api/api_exception.dart';
import 'package:bookeasy/api/practices_api.dart';
import 'package:bookeasy/api/session_client.dart';
import 'package:bookeasy/browse/browse_controllers.dart';
import 'package:bookeasy/browse/practice_code.dart';
import 'package:bookeasy/browse/slots_controller.dart';
import 'package:bookeasy/logic/load_controller.dart';
import 'package:bookeasy/models/plain_date.dart';
import 'package:bookeasy/models/slot.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fake_backend.dart';
import 'support/fake_business.dart';

const today = PlainDate(2027, 1, 4);

void main() {
  late FakeBackend backend;
  late FakeBusiness practice;
  late PracticesApi api;
  late ({String service, String sara, String ali}) ids;

  setUp(() {
    backend = FakeBackend()..addUser();
    practice = backend.businessOf('owner@example.com');
    ids = practice.setUpBookable();
    api = PracticesApi(
      SessionClient(
        backend.client,
        token: FakeBackend.tokenFor('sara@example.com'),
        onError: (_) {},
      ),
    );
  });

  Uri last() => backend.requests.last.url;

  test('requests match docs/api.md', () async {
    final id = practice.details!['id']! as String;
    await api.search('');
    expect(last().toString(), 'http://fake/api/practices');
    await api.search(r'50% a&b_\ +é');
    expect(last().queryParameters, {'search': r'50% a&b_\ +é'});
    expect((await api.practice(id)).name, 'Bright Dental');
    expect((await api.practiceByCode('ABC234')).id, id);
    expect(last().path, '/api/practices/by-code/ABC234');
    final range = await api.slots(
      practiceId: id,
      serviceId: ids.service,
      staffId: ids.sara,
      from: today,
      days: 28,
    );
    expect(last().path, '/api/practices/$id/slots');
    expect(last().queryParameters, {
      'serviceId': ids.service,
      'staffId': ids.sara,
      'from': '2027-01-04',
      'days': '28',
    });
    expect(range.days, hasLength(28));
    await api.slots(
      practiceId: id,
      serviceId: ids.service,
      staffId: null,
      from: null,
      days: 7,
    );
    expect(last().queryParameters.keys, ['serviceId', 'days']);
  });

  test('a practice code ignores capitals, spaces and dashes', () {
    expect(cleanCode(' abc-2 3\u20134 '), 'ABC234');
    expect(validateCode('abc 234'), isNull);
    expect(validateCode(' - '), 'Enter the code from your dentist');
    for (final wrong in ['ABC23', 'ABC2345', 'ABC230', 'ABCI23', 'ABC2é4']) {
      expect(validateCode(wrong), contains('6 letters and numbers'));
    }
  });

  test('a slot must be in UTC', () {
    expect(
      () => Slot.fromJson({
        'startsAt': '2027-01-04T09:00:00',
        'startTime': '09:00',
        'staffIds': <String>[],
      }),
      throwsFormatException,
    );
  });

  test('a day is grouped, and repeated times are numbered', () {
    Slot slot(int utcHour, int startTime) => Slot(
      startsAt: DateTime.utc(2027, 11, 7, utcHour),
      startTime: startTime,
      staffIds: const [],
    );
    final groups = groupSlots([
      slot(5, 60),
      slot(6, 60),
      slot(17, 12 * 60),
      slot(22, 17 * 60),
    ]);
    expect(groups.keys, DayPart.values);
    expect([for (final s in groups[DayPart.morning]!) s.repeat], [1, 2]);
    expect(groups[DayPart.afternoon]!.single.repeat, 0);
  });

  group('search', () {
    /// Every search waits until its answer is given by hand.
    late Map<String, Completer<http.Response>> answers;
    late PracticeSearchController search;

    setUp(() {
      answers = {};
      final client = ApiClient(
        baseUrl: 'http://fake/api',
        httpClient: MockClient(
          (request) =>
              (answers[request.url.queryParameters['search'] ?? ''] =
                      Completer())
                  .future,
        ),
      );
      search = PracticeSearchController(
        PracticesApi(SessionClient(client, token: 't', onError: (_) {})),
      );
    });

    void answer(String text) => answers[text]!.complete(
      FakeBackend.json(200, {
        'practices': [
          {'id': text, 'name': text, 'address': 'Street'},
        ],
        'hasMore': false,
      }),
    );

    test('waits for the typing to stop, and asks once', () {
      fakeAsync((async) {
        search.search('b');
        async.elapse(const Duration(milliseconds: 200));
        search.search('br ');
        async.elapse(const Duration(milliseconds: 200));
        expect(answers, isEmpty);
        async.elapse(const Duration(milliseconds: 200));
        expect(answers.keys, ['br']);
        search.search('br'); // Only a space was removed.
        async.elapse(const Duration(seconds: 1));
        expect(answers.keys, ['br']);
        search
          ..search('bri')
          ..searchNow();
        async.flushMicrotasks();
        expect(answers.keys, ['br', 'bri']);
        async.elapse(const Duration(seconds: 1));
        expect(answers.keys, ['br', 'bri']);
      });
    });

    test('a late answer never replaces a newer one', () {
      fakeAsync((async) {
        search.search('old');
        async.elapse(PracticeSearchController.typingDelay);
        search.search('new');
        answer('old');
        async.flushMicrotasks();
        expect(search.state, isA<Loading<PracticeSearchResult>>());
        async.elapse(PracticeSearchController.typingDelay);
        answer('new');
        async.flushMicrotasks();
        expect(search.value!.practices.single.name, 'new');
      });
    });

    test('an answer that comes after a newer one is ignored', () {
      fakeAsync((async) {
        search.search('old');
        async.elapse(PracticeSearchController.typingDelay);
        search.search('new');
        async.elapse(PracticeSearchController.typingDelay);
        answer('new');
        async.flushMicrotasks();
        answer('old');
        async.flushMicrotasks();
        expect(search.value!.practices.single.name, 'new');
      });
    });

    test('closing the page stops a waiting search', () {
      fakeAsync((async) {
        search
          ..search('x')
          ..dispose();
        async.elapse(const Duration(seconds: 1));
        expect(answers, isEmpty);
      });
    });
  });

  group('slots', () {
    /// Only the requests for times. The practice is asked for as well.
    List<http.Request> slotRequests() => [
      for (final request in backend.requests)
        if (request.url.path.endsWith('/slots')) request,
    ];

    BookingSlotsController controller({String? staffId}) =>
        BookingSlotsController(
          api,
          practiceId: practice.details!['id']! as String,
          serviceId: ids.service,
          staffId: staffId,
        );
    void free(int daysAhead, [List<String> times = const ['09:00']]) =>
        practice.addSlots(
          today.addDays(daysAhead),
          times,
          staffIds: [ids.ali, ids.sara],
        );

    test('chooses the first day with times and loads one range', () async {
      free(2);
      final slots = controller();
      await slots.load();
      expect(slots.selected, today.addDays(2));
      expect(slots.week, hasLength(7));
      expect(slots.hasPreviousWeek, isFalse);
      slots
        ..showNextWeek()
        ..showNextWeek(); // Needs the days that are loading already.
      await pumpEventQueue();
      slots.showNextWeek();
      await pumpEventQueue();
      expect(slots.week.first, today.addDays(21));
      // The empty week also looked for the next free day, up to lastDate.
      final starts = [
        for (final request in slotRequests())
          request.url.queryParameters['from'],
      ];
      expect(starts, [
        null,
        '2027-01-18',
        '2027-02-01',
        '2027-02-15',
        '2027-03-01',
        '2027-03-15',
        '2027-03-29',
      ]);
      expect(slots.nothingLater, isTrue);
      slots.showPreviousWeek();
      await pumpEventQueue();
      expect(slotRequests(), hasLength(7));
    });

    test('finds the next free day outside the loaded range', () async {
      free(60);
      final slots = controller();
      await slots.load();
      expect(slots.selected, today);
      expect(slots.nextFreeDay, today.addDays(60));
      expect(slots.nothingLater, isFalse);
      slots.select(slots.nextFreeDay!);
      await pumpEventQueue();
      expect(slots.week, contains(today.addDays(60)));
      expect(slots.slotsOn(slots.selected!), hasLength(1));
    });

    test('going away and back while days load still shows them', () async {
      free(0);
      free(30);
      final slots = controller();
      await slots.load();
      final hold = backend.hold = Completer<void>();
      slots
        ..select(today.addDays(30))
        ..select(today)
        ..select(today.addDays(30));
      expect(slots.loadingMore, isTrue);
      hold.complete();
      await pumpEventQueue();
      expect(slots.slotsOn(today.addDays(30)), hasLength(1));
      expect(slots.loadingMore, isFalse);
    });

    test('stops at the last day', () async {
      free(90);
      free(91);
      final slots = controller();
      await slots.load();
      slots.select(today.addDays(90));
      await pumpEventQueue();
      expect(slots.week.last, today.addDays(90));
      expect(slots.hasNextWeek, isFalse);
      expect(slots.nothingLater, isTrue);
    });

    test('an error while loading more keeps the loaded days', () async {
      final slots = controller();
      backend.intercept = (request) =>
          request.url.queryParameters.containsKey('from')
          ? FakeBackend.error(500, 'INTERNAL_ERROR')
          : null;
      await slots.load();
      expect(slots.value, isNotNull);
      expect(slots.moreError, isNotNull);
      expect(slots.nothingLater, isFalse);
      backend.intercept = null;
      await slots.loadMissing();
      expect(slots.moreError, isNull);
      expect(slots.nothingLater, isTrue);
    });

    test(
      'a mistake in the app stops the loading, and trying again works',
      () async {
        free(60);
        final slots = controller();
        backend.intercept = (request) =>
            slotRequests().length > 1 ? throw StateError('bug') : null;
        await slots.load();
        expect(slots.moreError!.kind, ApiErrorKind.app);
        expect(slots.loadingMore, isFalse);
        backend.intercept = null;
        await slots.loadMissing();
        expect(slots.moreError, isNull);
        expect(slots.nextFreeDay, today.addDays(60));
      },
    );

    test('a 429 stops the loading until the user tries again', () async {
      free(60);
      final slots = controller();
      backend.intercept = (request) => slotRequests().length > 3
          ? FakeBackend.error(429, 'RATE_LIMITED')
          : null;
      await slots.load();
      await pumpEventQueue();
      expect(slotRequests(), hasLength(4));
      expect(slots.moreError!.code, ApiErrorCode.rateLimited);
      expect(slots.loadingMore, isFalse);
      backend.intercept = null;
      await slots.loadMissing();
      expect(slots.nextFreeDay, today.addDays(60));
      // The days before the error were not loaded again.
      expect(slotRequests(), hasLength(6));
    });

    /// Refuses at some point, so that an endless loop fails and does not hang.
    void stopEndlessLoops() {
      final limit = backend.requests.length + 30;
      backend.intercept = (_) => backend.requests.length > limit
          ? FakeBackend.error(429, 'RATE_LIMITED')
          : null;
    }

    test('nothing is requested after closing while days load', () async {
      free(0);
      final slots = controller();
      await slots.load();
      final hold = backend.hold = Completer<void>();
      slots.select(today.addDays(20));
      await pumpEventQueue(); // Now the requests are on their way.
      final requests = backend.requests.length;
      stopEndlessLoops();
      slots.dispose();
      hold.complete();
      await pumpEventQueue();
      expect(backend.requests, hasLength(requests));
    });

    test('nothing is requested after closing during a refresh', () async {
      final slots = controller();
      free(0);
      await slots.load();
      practice.slots.clear(); // More days are needed after the refresh.
      final hold = backend.hold = Completer<void>();
      final refreshed = slots.refresh();
      await pumpEventQueue(); // Now the requests are on their way.
      final requests = backend.requests.length;
      stopEndlessLoops();
      slots.dispose();
      hold.complete();
      await refreshed;
      await pumpEventQueue();
      expect(backend.requests, hasLength(requests));
      await slots.refresh();
      await slots.load();
      expect(backend.requests, hasLength(requests));
    });

    test('refreshes do not overlap', () async {
      free(0);
      final slots = controller();
      await slots.load();
      final requests = slotRequests().length;
      expect(await Future.wait([slots.refresh(), slots.refresh()]), [
        true,
        true,
      ]);
      expect(slotRequests(), hasLength(requests + 1));
    });

    test('a refresh hides nothing that is known while it runs', () async {
      free(50);
      final slots = controller();
      await slots.load();
      final next = today.addDays(50);
      expect(slots.nextFreeDay, next);
      final seen = <PlainDate?>{};
      slots.addListener(() => seen.add(slots.nextFreeDay));
      expect(await slots.refresh(), isTrue);
      expect(seen, {next});
    });

    test('a failed refresh does not go on asking for more days', () async {
      free(50);
      final slots = controller();
      await slots.load();
      slots.select(today.addDays(7));
      final hold = backend.hold = Completer<void>();
      slots.select(today.addDays(77)); // Not loaded yet.
      final refreshed = slots.refresh();
      await pumpEventQueue();
      backend.offline = true;
      final requests = backend.requests.length;
      hold.complete();
      expect(await refreshed, isFalse);
      await pumpEventQueue();
      expect(backend.requests, hasLength(requests));
      expect(slots.loadingMore, isFalse);
      expect(slots.moreError, isNotNull);
    });

    test('the length and price always belong to the times', () async {
      free(0);
      final slots = controller();
      await slots.load();
      practice.services.single['priceCents'] = 100;
      await slots.refresh();
      expect(slots.value!.details.service.priceCents, 100);

      // A new length makes the days that were loaded before wrong too.
      practice.services.single['durationMin'] = 60;
      practice.slots.clear();
      free(20);
      slots.select(today.addDays(20));
      await pumpEventQueue();
      expect(slots.value!.details.service.durationMin, 60);
      expect(slots.slotsOn(today.addDays(20)), hasLength(1));
      expect(slots.slotsOn(today), anyOf(isNull, isEmpty));
    });

    test('a day that opens at midnight is not taken as empty', () async {
      final slots = controller();
      await slots.load();
      expect(slots.slotsOn(today.addDays(90)), isEmpty);
      expect(slots.slotsOn(today.addDays(91)), isNull);
    });

    test('refresh forgets old times and keeps the chosen day', () async {
      free(0);
      free(1);
      free(30);
      final slots = controller();
      await slots.load();
      slots.select(today.addDays(30));
      await pumpEventQueue();
      slots.select(today.addDays(1));
      practice.slots.clear();
      free(3);
      expect(await slots.refresh(), isTrue);
      expect(slots.selected, today.addDays(1));
      expect(slots.slotsOn(today.addDays(1)), isEmpty);
      expect(slots.nextFreeDay, today.addDays(3));
      expect(slots.slotsOn(today.addDays(30)), isNull);
    });

    test('a refresh and a week change at the same time both count', () async {
      free(0);
      free(29);
      final slots = controller();
      await slots.load();
      practice.slots.clear();
      free(30);
      final refreshed = slots.refresh();
      slots.select(today.addDays(28));
      await refreshed;
      await pumpEventQueue();
      expect(slots.slotsOn(today), anyOf(isNull, isEmpty));
      expect(slots.slotsOn(today.addDays(29)), isEmpty);
      expect(slots.nextFreeDay, today.addDays(30));
      expect(slots.loadingMore, isFalse);
    });

    test('moves on when midnight passes at the practice', () async {
      free(0);
      free(1);
      final slots = controller();
      await slots.load();
      expect(slots.selected, today);
      practice.today = today.addDays(1);
      await slots.refresh();
      expect(slots.week.first, today.addDays(1));
      expect(slots.selected, today.addDays(1));
    });

    test('a failed refresh keeps the old times', () async {
      free(0);
      final slots = controller();
      await slots.load();
      backend.offline = true;
      expect(await slots.refresh(), isFalse);
      expect(slots.slotsOn(today), hasLength(1));
    });

    test('a 404 while refreshing or loading more is final', () async {
      free(0);
      final slots = controller(staffId: ids.sara);
      await slots.load();
      practice.hours.remove(ids.sara);
      await slots.refresh();
      expect(slots.state, isA<LoadFailed<Availability>>());

      practice.addHours(ids.sara);
      await slots.load();
      practice.hours.remove(ids.sara);
      slots.select(today.addDays(40));
      await pumpEventQueue();
      final state = slots.state as LoadFailed<Availability>;
      expect(state.isGone, isTrue);
    });
  });
}
