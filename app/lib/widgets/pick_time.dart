import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:material_ui/material_ui.dart';

import 'app_dialog.dart';
import 'glass.dart';

/// Asks for a time of day in minutes after midnight. Null when the user
/// cancels.
Future<int?> pickTime(
  BuildContext context, {
  required String title,
  required int initial,
}) async {
  if (controlsAreNative(context)) {
    final picked = await showNativePicker(
      context,
      title: title,
      // Any day does; UTC has no hours that are skipped.
      initial: DateTime.utc(2020, 1, 1, initial ~/ 60, initial % 60),
      mode: CNDatePickerMode.time,
      style: CNDatePickerStyle.wheels,
    );
    return picked == null ? null : picked.hour * 60 + picked.minute;
  }
  final picked = await showTimePicker(
    context: context,
    useRootNavigator: false,
    helpText: title,
    initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
  );
  return picked == null ? null : picked.hour * 60 + picked.minute;
}

/// The date or time picker of iOS on a sheet of glass.
Future<DateTime?> showNativePicker(
  BuildContext context, {
  required String title,
  required DateTime initial,
  required CNDatePickerMode mode,
  required CNDatePickerStyle style,
  DateTime? first,
  DateTime? last,
}) => showDialog<DateTime>(
  context: context,
  useRootNavigator: false,
  builder: (context) {
    var value = initial;
    return StatefulBuilder(
      builder: (context, setState) => AppDialog(
        title: title,
        content: Center(
          child: CNDatePicker(
            value: value,
            onChanged: (picked) => setState(() => value = picked),
            mode: mode,
            style: style,
            minimumDate: first,
            maximumDate: last,
            tint: Theme.of(context).colorScheme.primary,
            semanticLabel: title,
          ),
        ),
        buttons: [
          (
            label: const Text('Cancel'),
            onPressed: () => Navigator.pop(context),
            kind: DialogButtonKind.plain,
          ),
          (
            label: const Text('OK'),
            onPressed: () => Navigator.pop(context, value),
            kind: DialogButtonKind.main,
          ),
        ],
      ),
    );
  },
);
