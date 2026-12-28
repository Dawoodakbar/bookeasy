import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/practices_api.dart';
import '../../auth/auth_controller.dart';
import '../../booking/customer_data.dart';
import '../../browse/browse_controllers.dart';
import '../../widgets/load_view.dart';
import '../../widgets/log_out_button.dart';
import '../../widgets/page_widgets.dart';
import '../account/account_screen.dart';
import '../account/confirm_email.dart';
import 'appointments_screen.dart';
import 'code_screen.dart';
import 'practice_screen.dart';

/// The customer home: search by name or address, or use a code.
class FindDentistScreen extends StatefulWidget {
  const FindDentistScreen({
    super.key,
    required this.auth,
    required this.customer,
    required this.userName,
  });

  final AuthController auth;
  final CustomerData customer;
  final String userName;

  @override
  State<FindDentistScreen> createState() => _FindDentistScreenState();
}

class _FindDentistScreenState extends State<FindDentistScreen> {
  static const _maxSearchLength = 100;

  late final _search = PracticeSearchController(widget.customer.practicesApi)
    ..load();
  final _text = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    _text.dispose();
    super.dispose();
  }

  void _open(String id) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PracticeScreen(
        api: widget.customer.practicesApi,
        customer: widget.customer,
        id: id,
        onGone: _search.refresh,
      ),
    ),
  );

  void _openCode() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          CodeScreen(customer: widget.customer, onGone: _search.refresh),
    ),
  );

  void _openAppointments() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AppointmentsScreen(customer: widget.customer),
    ),
  );

  void _clear() {
    _text.clear();
    _search
      ..search('')
      ..searchNow();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('BookEasy'),
      actions: [
        AccountButton(auth: widget.auth),
        LogOutButton(auth: widget.auth, inAppBar: true),
        const SizedBox(width: 8),
      ],
    ),
    body: PageBody(
      onRefresh: () => refreshOrExplain(context, _search),
      children: [
        Text('Hello, ${widget.userName}'),
        const SizedBox(height: 12),
        ConfirmEmailCard(auth: widget.auth),
        Card.outlined(
          margin: const EdgeInsets.only(bottom: 24),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.event_note_outlined),
            title: const Text('My appointments'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openAppointments,
          ),
        ),
        SectionHeader(
          'Find a dentist',
          action: OutlinedButton.icon(
            onPressed: _openCode,
            icon: const Icon(Icons.pin_outlined),
            label: const Text('Have a code?'),
          ),
        ),
        TextField(
          controller: _text,
          onChanged: _search.search,
          onSubmitted: (_) => _search.searchNow(),
          textInputAction: TextInputAction.search,
          inputFormatters: [LengthLimitingTextInputFormatter(_maxSearchLength)],
          decoration: InputDecoration(
            labelText: 'Name or address',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: ListenableBuilder(
              listenable: _text,
              builder: (_, _) => _text.text.isEmpty
                  ? const SizedBox.shrink()
                  : IconButton(
                      onPressed: _clear,
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        LoadView(controller: _search, builder: (_, result) => _results(result)),
      ],
    ),
  );

  Widget _results(PracticeSearchResult result) {
    final (:practices, :hasMore) = result;
    if (practices.isEmpty) {
      return _search.text.isEmpty
          ? const HintCard(
              announce: true,
              icon: Icons.storefront_outlined,
              title: 'No dentists yet',
              message:
                  'No practice is open for booking right now. Please look '
                  'again later.',
            )
          : HintCard(
              announce: true,
              icon: Icons.search_off,
              title: 'No dentist found',
              message:
                  'Nothing matches "${_search.text}". Check the spelling, or '
                  'try fewer words. If your dentist gave you a code, use '
                  'that instead.',
              actionLabel: 'Enter a code',
              onAction: _openCode,
            );
    }
    final count = practices.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            hasMore
                ? 'Showing the first $count. Type more of the name or address '
                      'to narrow the search.'
                : count == 1
                ? '1 practice'
                : '$count practices',
          ),
        ),
        const SizedBox(height: 8),
        for (final practice in practices)
          Card.outlined(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              title: Text(practice.name),
              subtitle: Text(practice.address),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(practice.id),
            ),
          ),
      ],
    );
  }
}
