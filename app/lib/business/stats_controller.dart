import '../api/stats_api.dart';
import '../logic/load_controller.dart';
import '../models/stats.dart';

class StatsController extends LoadController<Stats> {
  StatsController(this._api);

  /// The longest period the server accepts.
  static const maxDays = 366;

  final StatsApi _api;

  /// Whole weeks, so that weekdays can be compared.
  StatsPeriod _period = const LastDays(28);
  StatsPeriod get period => _period;

  @override
  Future<Stats> fetch() => _api.stats(_period);

  /// Shows loading, so that old numbers never look like the new period's.
  void select(StatsPeriod period) {
    _period = period;
    load();
  }
}
