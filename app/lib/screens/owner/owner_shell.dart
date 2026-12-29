import 'package:material_ui/material_ui.dart';

import '../../auth/auth_controller.dart';
import '../../business/business_controllers.dart';
import '../../models/business.dart';
import '../../widgets/app_page.dart';
import '../../widgets/auth_layout.dart';
import '../../widgets/glass.dart';
import '../../widgets/log_out_button.dart';
import '../account/account_screen.dart';
import 'calendar_section.dart';
import 'practice_section.dart';
import 'services_section.dart';
import 'staff_section.dart';
import 'stats_section.dart';

enum OwnerSection {
  calendar('Calendar', Icons.calendar_month_outlined, 'calendar'),
  stats('Stats', Icons.bar_chart_outlined, 'chart.bar'),
  services('Services', Icons.medical_services_outlined, 'cross.case'),
  staff('Staff', Icons.people_outline, 'person.2'),
  practice('Practice', Icons.storefront_outlined, 'storefront');

  const OwnerSection(this.label, this.icon, this.symbol);
  final String label;
  final IconData icon;

  /// The same picture from Apple's icons.
  final String symbol;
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

    return AppPage(
      title: business.name,
      actions: [
        AccountButton(auth: auth),
        LogOutButton(auth: auth, inAppBar: true),
      ],
      body: wide
          ? SafeArea(
              bottom: false,
              child: Row(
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
              ),
            )
          : body,
      bottomBar: wide
          ? null
          : hasGlass
          ? GlassTabBar(
              tabs: [
                for (final OwnerSection(:label, :symbol) in OwnerSection.values)
                  (
                    label: label,
                    symbol: symbol,
                    selectedSymbol: symbol == 'calendar'
                        ? symbol
                        : '$symbol.fill',
                  ),
              ],
              selected: _section.index,
              onSelect: (i) => _open(OwnerSection.values[i]),
            )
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
