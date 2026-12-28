import 'package:material_ui/material_ui.dart';

import '../../api/stats_api.dart';
import '../../business/business_controllers.dart';
import '../../business/stats_controller.dart';
import '../../models/plain_date.dart';
import '../../models/stats.dart';
import '../../widgets/bar_list.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/pick_date.dart';
import '../../widgets/refresh_on_return.dart';
import '../../widgets/time_format.dart';

/// Bookings, no-shows and busiest hours, for a chosen period.
class StatsSection extends StatefulWidget {
  const StatsSection({
    super.key,
    required this.controllers,
    required this.openCalendar,
  });

  final OwnerControllers controllers;
  final VoidCallback openCalendar;

  @override
  State<StatsSection> createState() => _StatsSectionState();
}

class _StatsSectionState extends State<StatsSection> with RefreshOnReturn {
  /// Customers can book this far ahead.
  static const _daysAhead = 90;

  static const _periods = {7: '7 days', 28: '4 weeks', 84: '12 weeks'};

  /// In the order people read a week. The server's 0 is Sunday.
  static const _weekdays = {
    1: 'Monday',
    2: 'Tuesday',
    3: 'Wednesday',
    4: 'Thursday',
    5: 'Friday',
    6: 'Saturday',
    0: 'Sunday',
  };

  StatsController get _stats => widget.controllers.stats;

  @override
  StatsController get shown => _stats;

  @override
  void initState() {
    super.initState();
    // After this frame, because others listen to the same controller.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _stats.value == null ? _stats.load() : update();
    });
  }

  /// The first day, and then the last. The second picker only offers days that
  /// make a period the server accepts.
  Future<void> _chooseDates() async {
    final value = _stats.value;
    final today = value?.today ?? PlainDate.fromDateTime(DateTime.now());
    final from = await pickDate(
      context,
      title: 'First day',
      initial: value?.from ?? today,
      first: today.addDays(-5 * 366),
      last: today.addDays(_daysAhead),
    );
    if (from == null || !mounted) return;
    final to = await pickDate(
      context,
      title: 'Last day',
      initial: value?.to ?? today,
      first: from,
      last: from.addDays(StatsController.maxDays - 1),
    );
    if (to == null || !mounted) return;
    _stats.select(ChosenDates(from, to));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _stats,
    builder: (context, _) {
      final period = _stats.period;
      return PageBody(
        onRefresh: refresh,
        children: [
          const SectionHeader('Stats'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final MapEntry(key: days, value: label) in _periods.entries)
                ChoiceChip(
                  label: Text(label),
                  selected: period is LastDays && period.days == days,
                  onSelected: (_) => _stats.select(LastDays(days)),
                ),
              ChoiceChip(
                label: const Text('Choose dates'),
                selected: period is ChosenDates,
                onSelected: (_) => _chooseDates(),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LoadView(controller: _stats, builder: _content),
        ],
      );
    },
  );

  Widget _content(BuildContext context, Stats stats) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        liveRegion: true,
        child: Text(
          stats.from == stats.to
              ? stats.from.label
              : '${stats.from.label} to ${stats.to.label}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      const SizedBox(height: 12),
      if (stats.total == 0 && stats.cancelled == 0)
        const HintCard(
          icon: Icons.bar_chart_outlined,
          title: 'No bookings in this period',
          message: 'Choose another period, or come back when there are some.',
        )
      else ...[
        _numbers(stats),
        if (stats.notMarked > 0) ...[
          const SizedBox(height: 8),
          HintCard(
            icon: Icons.help_outline,
            title: stats.notMarked == 1
                ? '1 visit is not marked yet'
                : '${stats.notMarked} visits are not marked yet',
            message:
                'Say in the calendar whether these people came. Until then, '
                'they are not part of the share of no-shows.',
            actionLabel: stats.notMarked == 1 ? 'Go to it' : 'Go to the first',
            onAction: () {
              if (stats.firstNotMarked case final day?) {
                widget.controllers.calendar.showDay(day);
              }
              widget.openCalendar();
            },
          ),
        ],
        if (stats.total > 0) ..._busy(stats),
      ],
    ],
  );

  Widget _numbers(Stats stats) => _NumberGrid([
    ('Bookings', stats.total, null),
    ('Completed', stats.completed, null),
    (
      'No-shows',
      stats.noShow,
      switch (stats.noShowShare) {
        null => null,
        final share => '${percentLabel(share)} of marked visits',
      },
    ),
    ('Not marked yet', stats.notMarked, null),
    ('Still to come', stats.upcoming, null),
    ('Cancelled', stats.cancelled, 'Not part of bookings'),
  ]);

  List<Widget> _busy(Stats stats) => [
    const SizedBox(height: 32),
    const SectionHeader('Busiest hours'),
    Text(switch (stats.busiest) {
      final top? =>
        'Most bookings start on ${_weekdays[top.weekday]} between '
            '${_hour(top.hour)} and ${_hour(top.hour + 1)}: ${top.count}.',
      null => 'No single hour of the week stands out.',
    }),
    const SizedBox(height: 16),
    _heading('Bookings by start time'),
    BarList([
      for (final hour in stats.hourRange) _bar(_hour(hour), stats.inHour(hour)),
    ]),
    const SizedBox(height: 24),
    _heading('Bookings by weekday'),
    BarList([
      for (final MapEntry(key: weekday, value: name) in _weekdays.entries)
        _bar(name, stats.onWeekday(weekday)),
    ]),
    if (!stats.hasWholeWeeks) ...[
      const SizedBox(height: 8),
      Text(
        'This period is not a number of whole weeks, so some weekdays are in '
        'it more often than others.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  ];

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  Bar _bar(String label, int count) => (
    label: label,
    value: count,
    semanticLabel: '$label: $count ${count == 1 ? 'booking' : 'bookings'}',
  );

  String _hour(int hour) => formatMinutes(context, hour % 24 * 60);
}

/// Such as `12%`. Never says none or all when that is not true.
String percentLabel(double share) => switch ((share * 100).round()) {
  0 when share > 0 => 'under 1%',
  100 when share < 1 => 'over 99%',
  final percent => '$percent%',
};

/// Numbers with their names, in as many columns as fit.
class _NumberGrid extends StatelessWidget {
  const _NumberGrid(this.numbers);

  final List<(String label, int value, String? note)> numbers;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      const gap = 8.0;
      final columns = (constraints.maxWidth / (150 * scale)).floor().clamp(
        1,
        3,
      );
      return Column(
        children: [
          for (var i = 0; i < numbers.length; i += columns) ...[
            if (i > 0) const SizedBox(height: gap),
            // Cards next to each other are equally tall.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + columns; j++) ...[
                    if (j > i) const SizedBox(width: gap),
                    Expanded(
                      child: j < numbers.length
                          ? _card(context, numbers[j])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _card(BuildContext context, (String, int, String?) number) {
    final (label, value, note) = number;
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Card.outlined(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: text.labelLarge),
              Text('$value', style: text.headlineMedium),
              if (note != null) Text(note, style: text.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
