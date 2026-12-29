import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../api/api_error_code.dart';
import '../../api/api_exception.dart';
import '../../browse/slots_controller.dart';
import '../../business/timezones.dart';
import '../../error_messages.dart';
import '../../models/plain_date.dart';
import '../../models/slot.dart';
import '../../widgets/app_page.dart';
import '../../widgets/error_view.dart';
import '../../widgets/form_controller.dart';
import '../../widgets/glass.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/refresh_on_return.dart';
import '../../widgets/time_format.dart';
import 'labels.dart';
import 'week_strip.dart';

/// Free times, for a new appointment or for moving one.
class TimesScreen<D extends SlotDetails> extends StatefulWidget {
  const TimesScreen({
    super.key,
    required this.create,
    required this.confirm,
    required this.gone,
    this.onGone,
    this.top,
  });

  /// How often the times are updated while people look at them.
  static const updateInterval = Duration(minutes: 1);

  /// Called once. This screen disposes the controller.
  final SlotsController<D> Function() create;

  /// The page that opens when a time is chosen. It closes with true when the
  /// slot turns out to be taken.
  final Widget Function(D details, PlainDate date, ShownSlot shown) confirm;

  /// Shown when any of the details turns out to be gone.
  final Widget Function(ApiException error) gone;

  /// Called at the same time, whatever way the user then takes back.
  final VoidCallback? onGone;

  /// Shown above the times.
  final Widget Function(BuildContext context, D details)? top;

  @override
  State<TimesScreen<D>> createState() => _TimesScreenState<D>();
}

class _TimesScreenState<D extends SlotDetails> extends State<TimesScreen<D>>
    with RefreshOnReturn {
  late final _slots = widget.create()..onGone = widget.onGone;
  late final Timer _timer;

  final _takenKey = GlobalKey();
  bool _taken = false;

  @override
  SlotsController<D> get shown => _slots;

  @override
  void initState() {
    super.initState();
    _slots.load();
    // Others may have booked, times pass, and so does midnight.
    _timer = Timer.periodic(TimesScreen.updateInterval, (_) => update());
  }

  @override
  void dispose() {
    _timer.cancel();
    _slots.dispose();
    super.dispose();
  }

  Future<void> _choose(PlainDate date, ShownSlot shown) async {
    setState(() => _taken = false);
    final taken = await Navigator.push(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => widget.confirm(_slots.value!.details, date, shown),
      ),
    );
    if (!mounted) return;
    if (taken ?? false) {
      setState(() => _taken = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final notice = _takenKey.currentContext;
        if (notice != null) scrollToShow(notice);
      });
    }
    await update();
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Choose a time',
    actions: [
      if (hasGlass)
        GlassIconButton(
          symbol: 'arrow.clockwise',
          label: 'Refresh times',
          onPressed: refresh,
        )
      else
        IconButton(
          onPressed: refresh,
          tooltip: 'Refresh times',
          icon: const Icon(Icons.refresh),
        ),
    ],
    body: LoadView(
      controller: _slots,
      gone: widget.gone,
      builder: (context, availability) => PageBody(
        onRefresh: refresh,
        children: [
          if (_taken) ...[
            ErrorBanner(
              key: _takenKey,
              ErrorInfo(codeMessage(ApiErrorCode.slotTaken)),
            ),
            const SizedBox(height: 16),
          ],
          if (widget.top case final top?) top(context, availability.details),
          Text(
            '${availability.details.serviceName}, '
            '${formatDuration(availability.details.durationMin)}, with '
            '${availability.details.staffName ?? anyoneLabel.toLowerCase()}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Times are shown in ${timezoneCity(availability.details.timezone)} time, '
            'where the practice is.',
          ),
          const SizedBox(height: 16),
          WeekStrip(slots: _slots),
          const SizedBox(height: 24),
          ..._day(context, availability.range),
        ],
      ),
    ),
  );

  List<Widget> _day(BuildContext context, SlotRange range) {
    final date = _slots.selected;
    final slots = date == null ? null : _slots.slotsOn(date);
    if (date == null || slots == null) return [_more('Loading times')];

    final groups = groupSlots(slots);
    final repeats = groups.values.any(
      (group) => group.any((shown) => shown.repeat > 0),
    );
    return [
      Semantics(
        liveRegion: true,
        child: SectionHeader(
          date == range.today ? 'Today, ${date.label}' : date.label,
        ),
      ),
      if (slots.isEmpty) ..._empty(range),
      if (repeats)
        const Padding(
          padding: EdgeInsets.only(bottom: 16),
          child: Text(
            'The clocks go back on this day, so some times come twice. "First" '
            'is before the change and "second" is after it.',
          ),
        ),
      for (final MapEntry(key: part, value: group) in groups.entries) ...[
        Semantics(
          header: true,
          child: Text(
            part.label,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 8),
        EvenGrid(
          minWidth: 96,
          children: [
            for (final shown in group)
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(88, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => _choose(date, shown),
                child: Text(
                  slotLabel(context, shown),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    ];
  }

  List<Widget> _empty(SlotRange range) => [
    const Text('No free times on this day.'),
    const SizedBox(height: 16),
    if (_slots.nextFreeDay case final next?)
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonal(
          onPressed: () => _slots.select(next),
          child: Text('Next free day: ${next.label}'),
        ),
      )
    else if (_slots.nothingLater)
      Text(
        'There are no later free times up to ${range.lastDate.label}, the last '
        'day that can be booked.'
        '${_slots.value?.details.staffName == null ? '' : ' Try "$anyoneLabel" instead.'}',
      )
    else
      _more('Looking for the next free day'),
  ];

  /// While more days load, or when that failed.
  Widget _more(String label) => switch (_slots.moreError) {
    final error? => ErrorView(
      loadError(error),
      centered: false,
      onRetry: _slots.loadMissing,
    ),
    _ => Row(
      children: [
        const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
      ],
    ),
  };
}
