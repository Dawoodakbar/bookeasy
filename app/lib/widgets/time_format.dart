import 'package:material_ui/material_ui.dart';

/// Such as `45 min` or `1 h 30 min`.
String formatDuration(int minutes) => [
  if (minutes >= 60) '${minutes ~/ 60} h',
  if (minutes % 60 != 0) '${minutes % 60} min',
].join(' ');

/// Shows minutes after midnight the way this device writes times.
String formatMinutes(BuildContext context, int minutes) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
