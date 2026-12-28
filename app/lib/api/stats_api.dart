import '../models/plain_date.dart';
import '../models/stats.dart';
import 'api_client.dart';
import 'session_client.dart';

/// Which appointments to count.
sealed class StatsPeriod {
  const StatsPeriod();
  Map<String, String> get _query;
}

/// The last [days] days, up to and including today at the practice. Only the
/// server knows what day that is.
class LastDays extends StatsPeriod {
  const LastDays(this.days);
  final int days;

  @override
  Map<String, String> get _query => {'days': '$days'};
}

/// Both dates are included.
class ChosenDates extends StatsPeriod {
  const ChosenDates(this.from, this.to);
  final PlainDate from;
  final PlainDate to;

  @override
  Map<String, String> get _query => {'from': '$from', 'to': '$to'};
}

/// Feature 6 (stats) in docs/api.md.
class StatsApi {
  const StatsApi(this._client);

  final SessionClient _client;

  Future<Stats> stats(StatsPeriod period) async => parseJson(
    await _client.get(apiPath(['business', 'stats'], period._query)),
    Stats.fromJson,
  );
}
