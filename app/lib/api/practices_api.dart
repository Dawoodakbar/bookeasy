import '../models/plain_date.dart';
import '../models/practice.dart';
import '../models/slot.dart';
import 'api_client.dart';
import 'session_client.dart';

typedef PracticeSearchResult = ({
  List<PracticeSummary> practices,
  bool hasMore,
});

/// Feature 3 (find a practice and see free slots) in docs/api.md.
class PracticesApi {
  const PracticesApi(this._client);

  final SessionClient _client;

  Future<PracticeSearchResult> search(String text) async {
    final json = await _client.get(
      apiPath(['practices'], {if (text.isNotEmpty) 'search': text}),
    );
    return (
      practices: parseJsonList(json['practices'], PracticeSummary.fromJson),
      hasMore: json['hasMore'] == true,
    );
  }

  Future<Practice> practice(String id) async =>
      _practice(await _client.get(apiPath(['practices', id])));

  Future<Practice> practiceByCode(String code) async =>
      _practice(await _client.get(apiPath(['practices', 'by-code', code])));

  /// Leave out [staffId] for anyone, and [from] for today at the practice.
  Future<SlotRange> slots({
    required String practiceId,
    required String serviceId,
    required String? staffId,
    required PlainDate? from,
    required int days,
  }) async => parseJson(
    await _client.get(
      apiPath(
        ['practices', practiceId, 'slots'],
        {
          'serviceId': serviceId,
          'staffId': ?staffId,
          if (from != null) 'from': '$from',
          'days': '$days',
        },
      ),
    ),
    SlotRange.fromJson,
  );

  static Practice _practice(Map<String, dynamic> json) =>
      parseJson(json['practice'], Practice.fromJson);
}
