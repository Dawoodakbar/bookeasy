import 'package:material_ui/material_ui.dart';

import '../../auth/auth_controller.dart';
import '../../business/business_controllers.dart';
import '../../models/business.dart';
import '../../widgets/auth_layout.dart';
import '../../widgets/log_out_button.dart';
import '../account/account_screen.dart';
import 'calendar_section.dart';
import 'practice_section.dart';
import 'services_section.dart';
import 'staff_section.dart';
import 'stats_section.dart';

enum OwnerSection {
  calendar('Calendar', Icons.calendar_month_outlined),
  stats('Stats', Icons.bar_chart_outlined),
  services('Services', Icons.medical_services_outlined),
  staff('Staff', Icons.people_outline),
  practice('Practice', Icons.storefront_outlined);

  const OwnerSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The owner's sections: a bottom bar on phones, a side rail on wide windows.
class OwnerShell extends StatefulWidget {
  const OwnerShell({
    super.key,
    required this.auth,
    required this.controllers,
    required this.business,
  });

  final AuthController auth;
  final OwnerControllers controllers;
  final Business business;

  @override
  State<OwnerShell> createState() => _OwnerShellState();
}

class _OwnerShellState extends State<OwnerShell> {
  /// Setting up comes first, because without it there is nothing to see.
  late OwnerSection _section = widget.business.bookable
      ? OwnerSection.calendar
      : OwnerSection.services;

  @override
  void initState() {
    super.initState();
    widget.controllers.services.load();
    widget.controllers.staff.load();
  }

  /// Also picks up changes made on another device.
  void _open(OwnerSection section) {
    setState(() => _section = section);
    _refresh(section);
  }

  void _refresh(OwnerSection section) {
    if (!mounted) return;
    final OwnerControllers(:services, :staff, :business) = widget.controllers;
    switch (section) {
      case OwnerSection.calendar:
      case OwnerSection.stats:
        break; // They load by themselves whenever they open.
      case OwnerSection.services:
        services.refresh();
      case OwnerSection.staff:
        services.refresh();
        staff.refresh();
      case OwnerSection.practice:
        business.refresh();
        services.refresh();
        staff.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= AuthLayout.wideBreakpoint;
    final OwnerShell(:auth, :controllers, :business) = widget;

    final body = switch (_section) {
      OwnerSection.calendar => CalendarSection(
        controllers: controllers,
        business: business,
        openPractice: () => _open(OwnerSection.practice),
      ),
      OwnerSection.stats => StatsSection(
        controllers: controllers,
        openCalendar: () => _open(OwnerSection.calendar),
      ),
      OwnerSection.services => ServicesSection(
        controllers: controllers,
        business: business,
        openStaff: () => _open(OwnerSection.staff),
      ),
      OwnerSection.staff => StaffSection(
        controllers: controllers,
        business: business,
        openServices: () => _open(OwnerSection.services),
      ),
      OwnerSection.practice => PracticeSection(
        controllers: controllers,
        business: business,
        openServices: () => _open(OwnerSection.services),
        openStaff: () => _open(OwnerSection.staff),
        refresh: () => _refresh(OwnerSection.practice),
      ),
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(business.name),
        actions: [
          AccountButton(auth: auth),
          LogOutButton(auth: auth, inAppBar: true),
          const SizedBox(width: 8),
        ],
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  scrollable: true,
                  labelType: NavigationRailLabelType.all,
                  selectedIndex: _section.index,
                  onDestinationSelected: (i) => _open(OwnerSection.values[i]),
                  destinations: [
                    for (final section in OwnerSection.values)
                      NavigationRailDestination(
                        icon: Icon(section.icon),
                        label: Text(section.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _section.index,
              onDestinationSelected: (i) => _open(OwnerSection.values[i]),
              destinations: [
                for (final section in OwnerSection.values)
                  NavigationDestination(
                    icon: Icon(section.icon),
                    label: section.label,
                  ),
              ],
            ),
    );
  }
}
