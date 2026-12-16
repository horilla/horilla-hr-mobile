import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_filter_chip.dart';
import '../../../shared/widgets/app_primitives.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../../shared/widgets/error_state_card.dart';
import '../data/helpdesk_api.dart';
import '../data/ticket_models.dart';

final _date = DateFormat('d MMM yyyy');

enum _Filter { all, open, closed }

/// The tickets this person can see, with a way in to raise a new one.
class TicketsScreen extends ConsumerStatefulWidget {
  const TicketsScreen({super.key});

  @override
  ConsumerState<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends ConsumerState<TicketsScreen> {
  _Filter _filter = _Filter.all;

  Future<void> _raise() async {
    final created = await context.push<bool>('/requests/helpdesk/new');
    if (created == true) ref.invalidate(ticketsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final tickets = ref.watch(ticketsProvider);

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(title: 'Helpdesk', onBack: () => context.pop()),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.brandStrong,
              onRefresh: () async => ref.refresh(ticketsProvider.future),
              child: _body(tickets),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(AsyncValue<List<Ticket>> tickets) {
    final data = tickets.value;
    final error = tickets.error;
    if (data == null && error != null) {
      return ErrorStateCard(
        failure: error is ApiFailure ? error : const ApiUnknown(),
        onRetry: () => ref.invalidate(ticketsProvider),
      );
    }

    final all = data ?? const <Ticket>[];
    final open = all.where((t) => !t.status.isClosed).length;
    final visible = switch (_filter) {
      _Filter.all => all,
      _Filter.open => all.where((t) => !t.status.isClosed).toList(),
      _Filter.closed => all.where((t) => t.status.isClosed).toList(),
    };

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.x6,
        AppSpace.screen,
        AppSpace.scrollBottom,
      ),
      children: [
        AppButton(
          label: 'Raise A Ticket',
          icon: Icons.add_rounded,
          onPressed: _raise,
        ),
        const SizedBox(height: AppSpace.x18),
        Row(
          children: [
            AppFilterChip(
              label: 'All ${all.length}',
              selected: _filter == _Filter.all,
              onTap: () => setState(() => _filter = _Filter.all),
            ),
            const SizedBox(width: AppSpace.x8),
            AppFilterChip(
              label: 'Open $open',
              selected: _filter == _Filter.open,
              onTap: () => setState(() => _filter = _Filter.open),
            ),
            const SizedBox(width: AppSpace.x8),
            AppFilterChip(
              label: 'Closed',
              selected: _filter == _Filter.closed,
              onTap: () => setState(() => _filter = _Filter.closed),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.x16),
        if (data == null) ...[
          const AppCard.skeleton(height: 96),
          const SizedBox(height: AppSpace.x10),
          const AppCard.skeleton(height: 96),
        ] else if (visible.isEmpty)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const EyebrowLabel('No Tickets'),
                const SizedBox(height: AppSpace.x8),
                Text(
                  all.isEmpty
                      ? 'Raise a ticket when you need help from HR, IT or '
                            'another team. It will show up here.'
                      : 'Nothing here. Try another filter.',
                  style: AppText.body,
                ),
              ],
            ),
          )
        else
          for (final ticket in visible) ...[
            _TicketCard(ticket: ticket),
            const SizedBox(height: AppSpace.x10),
          ],
      ],
    );
  }
}

class _TicketCard extends ConsumerWidget {
  const _TicketCard({required this.ticket});

  final Ticket ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final created = ticket.createdDate;
    return Semantics(
      button: true,
      label: '${ticket.code}, ${ticket.title}, ${ticket.status.label}',
      excludeSemantics: true,
      child: AppCard(
        onTap: () async {
          await context.push('/requests/helpdesk/${ticket.id}');
          ref.invalidate(ticketsProvider);
        },
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    ticket.code,
                    style: AppText.mono.copyWith(
                      fontSize: 11.5,
                      color: AppColors.ink3,
                    ),
                  ),
                ),
                StatusChip(ticket.status.label, tone: ticket.status.tone),
              ],
            ),
            const SizedBox(height: AppSpace.x8),
            Text(ticket.title, style: AppText.cardTitle),
            const SizedBox(height: AppSpace.x6),
            Text(
              [
                ?ticket.typeTitle,
                '${ticket.priority.label} Priority',
                if (created != null) _date.format(created),
              ].join(' · '),
              style: AppText.meta.copyWith(color: AppColors.ink3),
            ),
          ],
        ),
      ),
    );
  }
}
