/// Face registration requests waiting for the signed-in manager or admin.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../../shared/widgets/error_state_card.dart';
import '../../../shared/widgets/toast.dart';
import '../data/face_models.dart';
import '../data/facedetection_api.dart';

class FaceApprovalsScreen extends ConsumerWidget {
  const FaceApprovalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingRegistrationsProvider);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(
            title: 'Face Registration Requests',
            onBack: () => context.pop(),
          ),
          Expanded(
            child: pending.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => ErrorStateCard(
                failure: error is ApiFailure ? error : const ApiUnknown(),
                onRetry: () => ref.invalidate(pendingRegistrationsProvider),
              ),
              data: (items) => items.isEmpty
                  ? const Center(child: Text('No Requests Are Waiting.'))
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpace.screen),
                      itemCount: items.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppSpace.x12),
                      itemBuilder: (_, index) =>
                          _RequestCard(request: items[index]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RequestCard extends ConsumerStatefulWidget {
  const _RequestCard({required this.request});

  final PendingRegistration request;

  @override
  ConsumerState<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<_RequestCard> {
  bool _busy = false;

  Future<void> _decide(bool approve) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(facedetectionApiProvider)
          .decide(widget.request.id, approve: approve);
      ref
          .read(toastProvider.notifier)
          .show(approve ? 'Request Approved' : 'Request Declined');
      ref.invalidate(pendingRegistrationsProvider);
    } on FaceRefusal catch (refusal) {
      ref.read(toastProvider.notifier).show(refusal.message);
    } on ApiFailure catch (failure) {
      ref.read(toastProvider.notifier).show(failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.request.employee, style: AppText.cardTitle),
          const SizedBox(height: AppSpace.x6),
          Text('Asked To Register Their Face.', style: AppText.meta),
          const SizedBox(height: AppSpace.x12),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Decline',
                  tone: AppButtonTone.quiet,
                  onPressed: _busy ? null : () => _decide(false),
                ),
              ),
              const SizedBox(width: AppSpace.x12),
              Expanded(
                child: AppButton(
                  label: 'Approve',
                  onPressed: _busy ? null : () => _decide(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
