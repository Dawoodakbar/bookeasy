import 'package:material_ui/material_ui.dart';

import '../../api/practices_api.dart';
import '../../booking/customer_data.dart';
import '../../browse/browse_controllers.dart';
import '../../business/money.dart';
import '../../models/practice.dart';
import '../../models/service.dart';
import '../../widgets/app_page.dart';
import '../../widgets/load_view.dart';
import '../../widgets/page_widgets.dart';
import '../../widgets/time_format.dart';
import 'staff_choice_screen.dart';

/// What customers see of a practice.
class PracticeScreen extends StatefulWidget {
  const PracticeScreen({
    super.key,
    required this.api,
    required this.id,
    this.loaded,
    required this.customer,
    this.onGone,
  });

  final PracticesApi api;
  final String id;

  /// The practice, when it was loaded already.
  final Practice? loaded;

  /// Who is booking. Null for an owner looking at their own practice.
  final CustomerData? customer;
  bool get isPreview => customer == null;

  /// Called when the practice turns out to be gone, whatever way the user
  /// then takes back.
  final VoidCallback? onGone;

  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  late final _practice = PracticeController(
    widget.api,
    widget.id,
    loaded: widget.loaded,
  )..onGone = widget.onGone;

  @override
  void initState() {
    super.initState();
    if (widget.loaded == null) _practice.load();
  }

  @override
  void dispose() {
    _practice.dispose();
    super.dispose();
  }

  void _choose(Service service) {
    final thisPage = ModalRoute.of(context);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => StaffChoiceScreen(
          api: widget.api,
          customer: widget.customer,
          practiceId: widget.id,
          practice: _practice,
          serviceId: service.id,
          backToPractice: () {
            Navigator.popUntil(context, (route) => route == thisPage);
            _practice.refresh();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: widget.isPreview ? 'Preview' : 'Practice',
    body: LoadView(
      controller: _practice,
      gone: (_) => HintCard(
        icon: Icons.event_busy,
        title: 'This practice is not available',
        message: widget.isPreview
            ? 'Customers cannot find your practice right now.'
            : 'It is not open for booking any more. You can look for another '
                  'dentist.',
        actionLabel: widget.isPreview
            ? 'Back to your practice'
            : 'Find another dentist',
        onAction: () => Navigator.pop(context),
      ),
      builder: (context, practice) => PageBody(
        onRefresh: () => refreshOrExplain(context, _practice),
        children: [
          if (widget.isPreview) ...[
            const Text('This is what customers see.'),
            const SizedBox(height: 12),
          ],
          Semantics(
            header: true,
            child: Text(
              practice.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: 4),
          Text(practice.address),
          const SizedBox(height: 24),
          const SectionHeader('Choose a service'),
          if (practice.services.isEmpty)
            const Text('There is nothing to book here right now.'),
          for (final service in practice.services)
            Card.outlined(
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                title: Text(service.name),
                subtitle: Text(
                  '${formatDuration(service.durationMin)} - '
                  '${formatPrice(service.priceCents, practice.currency)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _choose(service),
              ),
            ),
        ],
      ),
    ),
  );
}
