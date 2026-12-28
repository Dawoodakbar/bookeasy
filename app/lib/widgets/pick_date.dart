import 'package:material_ui/material_ui.dart';

import '../models/plain_date.dart';

/// Asks for a date from [first] to [last]. Null when the user cancels.
Future<PlainDate?> pickDate(
  BuildContext context, {
  required String title,
  required PlainDate initial,
  required PlainDate first,
  required PlainDate last,
}) async {
  // The picker refuses to open on a date outside its range.
  final opensOn = initial.isBefore(first)
      ? first
      : last.isBefore(initial)
      ? last
      : initial;
  final picked = await showDatePicker(
    context: context,
    useRootNavigator: false,
    helpText: title,
    initialDate: opensOn.toDateTime(),
    firstDate: first.toDateTime(),
    lastDate: last.toDateTime(),
  );
  return picked == null ? null : PlainDate.fromDateTime(picked);
}
