import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/fresh_data.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_primitives.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../../shared/widgets/error_state_card.dart';
import '../../../shared/widgets/search_field.dart';
import '../data/payroll_api.dart';
import '../data/payroll_models.dart';

class PayslipsScreen extends StatelessWidget {
  const PayslipsScreen({super.key});

  /// Opening it again shows the payslips as they are now.
  @override
  Widget build(BuildContext context) =>
      RefreshOnOpen(providers: [payslipsProvider], child: const _PayslipsView());
}

class _PayslipsView extends ConsumerStatefulWidget {
  const _PayslipsView();

  @override
  ConsumerState<_PayslipsView> createState() => _PayslipsViewState();
}

class _PayslipsViewState extends ConsumerState<_PayslipsView> {
  /// The next page is fetched this far before the end of the list, so it is
  /// usually there by the time the end is reached.
  static const _loadAhead = 400.0;

  late final _search = TextEditingController(
    text: ref.read(payslipSearchProvider),
  );
  final _scroll = ScrollController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Search asks the server, so it waits for a pause in typing rather than
  /// sending a request per keystroke.
  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      ref.read(payslipSearchProvider.notifier).update(value.trim());
    });
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        notification.metrics.extentAfter < _loadAhead) {
      ref.read(payslipsProvider.notifier).loadMore();
    }
    return false;
  }

  /// A short list, such as a search with a few hits, may not fill the screen,
  /// so there is nothing to scroll and the next page would never be asked for.
  void _fillScreen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_scroll.position.maxScrollExtent <= 0) {
        ref.read(payslipsProvider.notifier).loadMore();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final payslips = ref.watch(payslipsProvider);
    final symbol = ref.watch(currencySymbolProvider);
    final searching = ref.watch(payslipSearchProvider).isNotEmpty;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(
            title: 'Payroll',
            onBack: () =>
                context.canPop() ? context.pop() : context.go('/home'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.screen,
              AppSpace.x6,
              AppSpace.screen,
              AppSpace.x4,
            ),
            child: AppSearchField(
              controller: _search,
              onChanged: _onSearchChanged,
              hint: 'Search by name or badge ID',
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.brandStrong,
              onRefresh: () async => ref.refresh(payslipsProvider.future),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: _body(payslips, symbol, searching),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(
    AsyncValue<PayslipList> payslips,
    String? symbol,
    bool searching,
  ) {
    final data = payslips.value;
    if (data != null) {
      if (data.hasMore && !data.loadingMore && !data.loadMoreFailed) {
        _fillScreen();
      }
      return _PayslipsBody(
        list: data,
        symbol: symbol,
        searching: searching,
        controller: _scroll,
        onRetryMore: () => ref.read(payslipsProvider.notifier).loadMore(),
      );
    }

    final error = payslips.error;
    if (error != null) {
      return ErrorStateCard(
        failure: error is ApiFailure ? error : const ApiUnknown(),
        onRetry: () => ref.invalidate(payslipsProvider),
      );
    }
    return _PayslipsSkeleton(controller: _scroll);
  }
}

class _PayslipsBody extends StatelessWidget {
  const _PayslipsBody({
    required this.list,
    required this.symbol,
    required this.searching,
    required this.controller,
    required this.onRetryMore,
  });

  final PayslipList list;
  final String? symbol;
  final bool searching;
  final ScrollController controller;
  final VoidCallback onRetryMore;

  @override
  Widget build(BuildContext context) {
    final payslips = list.items;
    if (payslips.isEmpty) {
      return ListView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpace.screen),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EyebrowLabel(searching ? 'No matches' : 'No payslips yet'),
                const SizedBox(height: AppSpace.x8),
                Text(
                  searching
                      ? 'No payslips matched that search. Check the spelling, '
                            'or try a first or last name on its own.'
                      : 'Payslips appear here once payroll has been run for '
                            'you.',
                  style: AppText.body,
                ),
              ],
            ),
          ),
        ],
      );
    }

    // While searching, the newest result is just a result, not "the latest".
    final latest = searching ? null : payslips.first;
    final rows = searching ? payslips : payslips.skip(1).toList();
    final total = list.total ?? payslips.length;

    return ListView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.x18,
        AppSpace.screen,
        AppSpace.scrollBottom,
      ),
      children: [
        if (latest != null) _LatestPayslipHero(payslip: latest, symbol: symbol),
        if (rows.isNotEmpty) ...[
          if (latest != null) const SizedBox(height: AppSpace.x20),
          if (searching)
            EyebrowLabel('$total ${total == 1 ? 'payslip' : 'payslips'}')
          else
            const SectionHeader(title: 'Earlier payslips'),
          const SizedBox(height: AppSpace.x12),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.line2),
                  _PayslipRow(payslip: rows[i], symbol: symbol),
                ],
              ],
            ),
          ),
        ],
        if (list.loadingMore) ...[
          const SizedBox(height: AppSpace.x12),
          const AppCard.skeleton(height: 56),
        ] else if (list.loadMoreFailed) ...[
          const SizedBox(height: AppSpace.x12),
          Semantics(
            button: true,
            label: 'Try loading more payslips again',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRetryMore,
              child: SizedBox(
                height: kMinHitTarget,
                child: Center(
                  child: Text(
                    'Could not load more. Tap to try again.',
                    style: AppText.meta.copyWith(color: AppColors.danger),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _LatestPayslipHero extends StatelessWidget {
  const _LatestPayslipHero({required this.payslip, required this.symbol});

  final PayslipSummary payslip;
  final String? symbol;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => context.push('/requests/payslips/${payslip.id}'),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpace.x20),
        decoration: BoxDecoration(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(AppRadii.hero),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'LATEST · ${DateFormat('MMMM yyyy').format(payslip.endDate).toUpperCase()}',
              style: AppText.eyebrow.copyWith(color: AppColors.onDark2),
            ),
            if (payslip.employeeName != null) ...[
              const SizedBox(height: AppSpace.x8),
              Text(
                payslip.employeeName!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.cardTitle.copyWith(
                  color: AppColors.surface,
                  fontSize: 16,
                ),
              ),
            ],
            const SizedBox(height: AppSpace.x12),
            Text(
              Money(payslip.netPay, symbol: symbol).formatted,
              style: AppText.heroNumber.copyWith(color: AppColors.surface),
            ),
            const SizedBox(height: AppSpace.x4),
            Text(
              payslip.bankLast4 == null
                  ? 'Net pay'
                  : 'Net pay · ••${payslip.bankLast4}',
              style: AppText.meta.copyWith(color: AppColors.onDark2),
            ),
            const SizedBox(height: AppSpace.x18),
            Row(
              children: [
                Expanded(
                  child: _InsetTile(
                    label: 'Gross',
                    value: Money(payslip.grossPay, symbol: symbol).formatted,
                  ),
                ),
                const SizedBox(width: AppSpace.x10),
                Expanded(
                  child: _InsetTile(
                    label: 'Deductions',
                    value: Money(payslip.deduction, symbol: symbol).formatted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InsetTile extends StatelessWidget {
  const _InsetTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.x12),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(AppRadii.button),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: AppText.eyebrow.copyWith(color: AppColors.onDark2),
          ),
          const SizedBox(height: AppSpace.x6),
          Text(
            value,
            style: AppText.mono.copyWith(
              color: AppColors.surface,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _PayslipRow extends StatelessWidget {
  const _PayslipRow({required this.payslip, required this.symbol});

  final PayslipSummary payslip;
  final String? symbol;

  @override
  Widget build(BuildContext context) {
    final month = DateFormat('MMMM yyyy').format(payslip.endDate);
    // With a name the row says whose it is first; without one (older servers)
    // the month is the title, as before.
    final name = payslip.employeeName;
    final meta = [
      if (name != null) month,
      if (payslip.daysLine != null) payslip.daysLine!,
    ].join(' · ');

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push('/requests/payslips/${payslip.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.x16,
          vertical: AppSpace.x14,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name ?? month,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.cardTitle.copyWith(fontSize: 14),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.meta,
                    ),
                  ],
                ],
              ),
            ),
            Text(
              Money(payslip.netPay, symbol: symbol).formatted,
              style: AppText.mono.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: AppSpace.x6),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.ink4),
          ],
        ),
      ),
    );
  }
}

class _PayslipsSkeleton extends StatelessWidget {
  const _PayslipsSkeleton({required this.controller});

  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.screen,
        AppSpace.x18,
        AppSpace.screen,
        AppSpace.scrollBottom,
      ),
      children: const [
        AppCard.skeleton(height: 180),
        SizedBox(height: AppSpace.x20),
        AppCard.skeleton(height: 160),
      ],
    );
  }
}
