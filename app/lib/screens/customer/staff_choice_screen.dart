import 'package:material_ui/material_ui.dart';

import '../../api/api_error_code.dart';
import '../../api/api_exception.dart';
import '../../api/practices_api.dart';
import '../../booking/customer_data.dart';
import '../../browse/browse_controllers.dart';
import '../../browse/slots_controller.dart';
import '../../models/staff_member.dart';
import '../../widgets/app_page.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import 'labels.dart';
import 'summary_screen.dart';
import 'times_screen.dart';

class StaffChoiceScreen extends StatelessWidget {
  const StaffChoiceScreen({
    super.key,
    required this.api,
    required this.customer,
    required this.practiceId,
    required this.practice,
    required this.serviceId,
    required this.backToPractice,
  });

  final PracticesApi api;

  /// Null for an owner's preview.
  final CustomerData? customer;
  final String practiceId;
  final PracticeController practice;
  final String serviceId;

  /// Goes back to the practice page and loads it again.
  final VoidCallback backToPractice;

  void _open(BuildContext context, [StaffMember? member]) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => TimesScreen(
        create: () => BookingSlotsController(
          api,
          practiceId: practiceId,
          serviceId: serviceId,
          staffId: member?.id,
        ),
        confirm: (details, date, shown) => SummaryScreen(
          customer: customer,
          details: details,
          date: date,
          shown: shown,
          backToPractice: backToPractice,
        ),
        gone: (error) => _gone(error, member?.name),
        // Also right when the user goes back without the button.
        onGone: practice.refresh,
      ),
    ),
  );

  Widget _gone(ApiException error, String? staffName) => HintCard(
    icon: Icons.event_busy,
    title: switch (error.code) {
      ApiErrorCode.serviceNotFound => 'This service is not available any more',
      ApiErrorCode.staffNotFound when staffName != null =>
        '$staffName is not available any more',
      ApiErrorCode.practiceNotFound =>
        'This practice is not available any more',
      _ => 'This is not available any more',
    },
    message: staffName == null
        ? 'The practice may have changed its services. Please choose again.'
        : 'The practice may have changed its services, or $staffName may not '
              'offer this any more. Please choose again.',
    actionLabel: 'Back to the practice',
    onAction: backToPractice,
  );

  @override
  Widget build(BuildContext context) {
    final gone = HintCard(
      icon: Icons.event_busy,
      title: 'This service is not available',
      message: 'The practice does not offer it any more.',
      actionLabel: 'Back to the practice',
      onAction: backToPractice,
    );
    return AppPage(
      title: 'Choose who',
      body: LoadView(
        controller: practice,
        gone: (_) => gone,
        builder: (context, practice) {
          final service = practice.services
              .where((service) => service.id == serviceId)
              .firstOrNull;
          if (service == null) return PageBody(children: [gone]);
          return PageBody(
            children: [
              SectionHeader('Who should do your ${service.name}?'),
              Card.outlined(
                margin: const EdgeInsets.only(bottom: 8),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: const Text(anyoneLabel),
                  subtitle: const Text('Shows the most times'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context),
                ),
              ),
              for (final member in practice.staffOffering(service))
                Card.outlined(
                  margin: const EdgeInsets.only(bottom: 8),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(member.name),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(context, member),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
