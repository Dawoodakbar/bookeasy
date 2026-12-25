import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../models/business.dart';
import '../../models/service.dart';
import '../../models/staff_member.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import 'staff_form.dart';
import 'staff_page.dart';

/// The names of the services a staff member offers.
String serviceNames(StaffMember member, List<Service> services) {
  final names = [
    for (final service in services)
      if (member.serviceIds.contains(service.id)) service.name,
  ];
  return names.isEmpty ? 'No services chosen yet' : names.join(', ');
}

class StaffSection extends StatelessWidget {
  const StaffSection({
    super.key,
    required this.controllers,
    required this.business,
    required this.openServices,
  });

  final OwnerControllers controllers;
  final Business business;
  final VoidCallback openServices;

  void _open(BuildContext context, String staffId) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => StaffPage(
        controllers: controllers,
        staffId: staffId,
        timezone: business.timezone,
      ),
    ),
  );

  Future<void> _add(BuildContext context) async {
    final member = await Navigator.push(
      context,
      MaterialPageRoute<StaffMember>(
        builder: (_) => StaffForm(controllers: controllers),
      ),
    );
    // Hours are the next step, and they are on the staff member's page.
    if (member != null && context.mounted) _open(context, member.id);
  }

  @override
  Widget build(BuildContext context) => LoadView(
    controller: controllers.services,
    builder: (context, services) => LoadView(
      controller: controllers.staff,
      builder: (context, staff) => PageBody(
        children: [
          SectionHeader(
            'Staff',
            action: staff.isEmpty
                ? null
                : FilledButton.icon(
                    onPressed: () => _add(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Add staff'),
                  ),
          ),
          if (staff.isEmpty && services.isEmpty)
            HintCard(
              icon: Icons.medical_services_outlined,
              title: 'Add your services first',
              message:
                  'Then you can say which services each staff member offers.',
              actionLabel: 'Go to services',
              onAction: openServices,
            )
          else if (staff.isEmpty)
            HintCard(
              icon: Icons.people_outline,
              title: 'Add the people who see patients',
              message:
                  'Choose the services each one offers. Working hours come '
                  'next.',
              actionLabel: 'Add your first staff member',
              onAction: () => _add(context),
            ),
          for (final member in staff)
            Card.outlined(
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                title: Text(member.name),
                subtitle: Text(serviceNames(member, services)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, member.id),
              ),
            ),
        ],
      ),
    ),
  );
}
