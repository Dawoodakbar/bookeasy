import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../business/money.dart';
import '../../error_messages.dart';
import '../../models/business.dart';
import '../../models/service.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/time_format.dart';
import 'service_form.dart';

class ServicesSection extends StatelessWidget {
  const ServicesSection({
    super.key,
    required this.controllers,
    required this.business,
    required this.openStaff,
  });

  final OwnerControllers controllers;
  final Business business;
  final VoidCallback openStaff;

  void _edit(BuildContext context, [Service? service]) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ServiceForm(
        services: controllers.services,
        currency: business.currency,
        service: service,
      ),
    ),
  );

  void _remove(BuildContext context, Service service) => confirmRemove(
    context,
    title: 'Remove ${service.name}?',
    message:
        'It will disappear from this list and from every staff member who '
        'offers it.',
    remove: () => controllers.services.remove(service.id),
    describe: (error) => removeError(
      error,
      hasAppointments: serviceHasAppointments(service.name),
    ),
  );

  @override
  Widget build(BuildContext context) => LoadView(
    controller: controllers.services,
    builder: (context, services) => PageBody(
      children: [
        SectionHeader(
          'Services',
          action: services.isEmpty
              ? null
              : FilledButton.icon(
                  onPressed: () => _edit(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Add service'),
                ),
        ),
        if (services.isEmpty)
          HintCard(
            icon: Icons.medical_services_outlined,
            title: 'Start with your services',
            message:
                'Add what patients can book, such as a check-up or cleaning, '
                'with how long it takes and the price. Staff come next.',
            actionLabel: 'Add your first service',
            onAction: () => _edit(context),
          ),
        for (final service in services)
          Card.outlined(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              title: Text(service.name),
              subtitle: Text(
                '${formatDuration(service.durationMin)} - '
                '${formatPrice(service.priceCents, business.currency)}',
              ),
              onTap: () => _edit(context, service),
              trailing: IconButton(
                tooltip: 'Remove ${service.name}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _remove(context, service),
              ),
            ),
          ),
        if (services.isNotEmpty)
          ListenableBuilder(
            listenable: controllers.staff,
            builder: (context, _) => controllers.staff.value?.isEmpty ?? false
                ? HintCard(
                    icon: Icons.people_outline,
                    title: 'Next: add your staff',
                    message:
                        'Say who works here and which services they offer.',
                    actionLabel: 'Go to staff',
                    onAction: openStaff,
                  )
                : const SizedBox.shrink(),
          ),
      ],
    ),
  );
}
