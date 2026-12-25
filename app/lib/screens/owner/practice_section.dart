import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../business/money.dart';
import '../../business/timezones.dart';
import '../../models/business.dart';
import '../../widgets/page_widgets.dart';
import 'practice_form.dart';

class PracticeSection extends StatelessWidget {
  const PracticeSection({
    super.key,
    required this.controllers,
    required this.business,
  });

  final OwnerControllers controllers;
  final Business business;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      SectionHeader(
        'Practice',
        action: OutlinedButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => PracticeForm.edit(
                controllers: controllers,
                business: business,
              ),
            ),
          ),
          child: const Text('Edit details'),
        ),
      ),
      for (final (label, value) in [
        ('Name', business.name),
        ('Address', business.address),
        ('Time zone', displayTimezone(business.timezone)),
        ('Currency', currencyLabel(business.currency)),
      ])
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label, style: Theme.of(context).textTheme.labelLarge),
          subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge),
        ),
    ],
  );
}
