import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../business/business_controllers.dart';
import '../../business/money.dart';
import '../../business/timezones.dart';
import '../../models/business.dart';
import '../../widgets/page_widgets.dart';
import '../customer/practice_screen.dart';
import 'practice_form.dart';
import 'staff_page.dart';

class PracticeSection extends StatelessWidget {
  const PracticeSection({
    super.key,
    required this.controllers,
    required this.business,
    required this.openServices,
    required this.openStaff,
    required this.refresh,
  });

  final OwnerControllers controllers;
  final Business business;
  final VoidCallback openServices;
  final VoidCallback openStaff;

  /// Loads everything this section shows again.
  final VoidCallback refresh;

  Future<void> _preview(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PracticeScreen(
          api: controllers.practicesApi,
          id: business.id,
          customer: null,
          onGone: controllers.business.recheckAfterChange,
        ),
      ),
    );
    refresh();
  }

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
      ListenableBuilder(
        listenable: Listenable.merge([
          controllers.business,
          controllers.services,
          controllers.staff,
        ]),
        builder: (context, _) => _status(context),
      ),
      const SizedBox(height: 16),
      _CodeCard(business.code),
      const SizedBox(height: 16),
      DetailsList([
        ('Name', business.name),
        ('Address', business.address),
        ('Time zone', displayTimezone(business.timezone)),
        ('Currency', currencyLabel(business.currency)),
      ]),
    ],
  );

  /// Whether customers can find the practice, and what to do if not.
  Widget _status(BuildContext context) {
    if (controllers.business.mayBeOutdated) {
      return controllers.business.checking
          ? const HintCard(
              icon: Icons.hourglass_empty,
              title: 'Checking your practice',
              message: 'We are checking whether customers can find it.',
            )
          : HintCard(
              icon: Icons.sync_problem,
              title: 'We could not check your practice',
              message:
                  'We do not know right now whether customers can find it. '
                  'Anything you saved is safe.',
              actionLabel: 'Try again',
              onAction: refresh,
            );
    }
    if (business.bookable) {
      return HintCard(
        icon: Icons.check_circle_outline,
        title: 'Customers can find your practice',
        message: 'They can search for its name or address, or use your code.',
        actionLabel: 'Preview',
        onAction: () => _preview(context),
      );
    }

    const title = 'Customers cannot find your practice yet';
    final services = controllers.services.value;
    final staff = controllers.staff.value;
    final listsMayBeOld =
        controllers.services.refreshError != null ||
        controllers.staff.refreshError != null;
    if (services == null || staff == null || listsMayBeOld) {
      return HintCard(
        icon: Icons.visibility_off_outlined,
        title: title,
        message:
            'You need a service, a staff member who offers it, and working '
            'hours for that staff member.',
        actionLabel: 'Go to staff',
        onAction: openStaff,
      );
    }
    final (message, label, action) = switch (nextSetUpStep(services, staff)) {
      SetUpStep.service => (
        'First, add a service that customers can book.',
        'Go to services',
        openServices,
      ),
      SetUpStep.staffForService => (
        staff.isEmpty
            ? 'Next, add a staff member who offers one of your services.'
            : 'None of your staff offers a service. Open a staff member and '
                  'choose their services.',
        'Go to staff',
        openStaff,
      ),
      SetUpStep.workingHours => _hoursStep(context),
    };
    return HintCard(
      icon: Icons.visibility_off_outlined,
      title: title,
      message: message,
      actionLabel: label,
      onAction: action,
    );
  }

  (String, String, VoidCallback) _hoursStep(BuildContext context) {
    final offering = [
      for (final member in controllers.staff.value!)
        if (member.serviceIds.isNotEmpty) member,
    ];
    if (offering case [final member]) {
      return (
        '${member.name} has no working hours yet. Set them, so that customers '
            'have times to choose from.',
        'Set hours for ${member.name}',
        () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => StaffPage(
              controllers: controllers,
              staffId: member.id,
              timezone: business.timezone,
            ),
          ),
        ),
      );
    }
    return (
      'Nobody who offers a service has working hours yet. Open a staff member '
          'and set their hours.',
      'Go to staff',
      openStaff,
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard(this.code);

  final String code;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var message = 'Code copied';
    try {
      await Clipboard.setData(ClipboardData(text: code));
    } on PlatformException {
      message = 'We could not copy the code. Please write it down.';
    }
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your practice code', style: text.titleMedium),
            const SizedBox(height: 4),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  code,
                  // Read letter by letter, not as a word.
                  semanticsLabel: code.split('').join(' '),
                  style: text.displaySmall?.copyWith(
                    letterSpacing: 4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copy(context),
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Give it to your patients, so they can find your practice in '
              'the app. It never changes.',
            ),
          ],
        ),
      ),
    );
  }
}
