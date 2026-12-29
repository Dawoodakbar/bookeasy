import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../business/timezones.dart';
import '../../widgets/app_page.dart';
import '../../widgets/load_view.dart';

/// A searchable list. Closes with the server's name for the chosen time zone.
class TimezonePicker extends StatefulWidget {
  const TimezonePicker({super.key, required this.timezones});

  final TimezonesController timezones;

  @override
  State<TimezonePicker> createState() => _TimezonePickerState();
}

class _TimezonePickerState extends State<TimezonePicker> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (widget.timezones.value == null) widget.timezones.load();
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Time zone',
    body: SafeArea(
      child: LoadView(
        controller: widget.timezones,
        builder: (context, timezones) {
          final found = searchTimezones(timezones, _query);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      autofocus: true,
                      autocorrect: false,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        labelText: 'Search for a city',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (query) => setState(() => _query = query),
                    ),
                  ),
                  Expanded(
                    child: found.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'Nothing found. Try the nearest large city.',
                            ),
                          )
                        : ListView.builder(
                            itemCount: found.length,
                            itemBuilder: (context, index) => ListTile(
                              title: Text(displayTimezone(found[index])),
                              onTap: () => Navigator.pop(context, found[index]),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}
