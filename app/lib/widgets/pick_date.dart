import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:material_ui/material_ui.dart';

import '../models/plain_date.dart';
import 'glass.dart';
import 'pick_time.dart';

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
  if (controlsAreNative(context)) {
    final picked = await showNativePicker(
      context,
      title: title,
      initial: opensOn.toDateTime(),
      first: first.toDateTime(),
      last: last.toDateTime(),
      mode: CNDatePickerMode.date,
      style: CNDatePickerStyle.inline,
    );
    return picked == null ? null : PlainDate.fromDateTime(picked);
  }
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
