import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/attachment.dart';
import '../../../core/auth/session.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/attachment_picker.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_primitives.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../../shared/widgets/error_state_card.dart';
import '../../../shared/widgets/pressable.dart';
import '../../../shared/widgets/toast.dart';
import '../data/helpdesk_api.dart';
import '../data/ticket_models.dart';
import 'ticket_attachments.dart';

final _date = DateFormat('d MMM yyyy');
final _stamp = DateFormat('d MMM, h:mm a');

/// One ticket and its conversation, with a box to reply.
class TicketDetailScreen extends ConsumerStatefulWidget {
  const TicketDetailScreen({super.key, required this.ticketId});

  final int ticketId;

  @override
  ConsumerState<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends ConsumerState<TicketDetailScreen> {
  final _reply = TextEditingController();
  PickedAttachment? _file;
  bool _sending = false;
  bool _changing = false;
  String? _error;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _attach() async {
    final PickedAttachment? picked;
    try {
      picked = await ref.read(attachmentPickerProvider).pick();
    } on Exception {
      setState(() => _error = 'Could Not Open Your Files.');
      return;
    }
    if (picked == null || !mounted) return;
    if (picked.size > PickedAttachment.maxBytes) {
      setState(() => _error = 'That File Is Over 10 MB. Choose A Smaller One.');
      return;
    }
    setState(() {
      _file = picked;
      _error = null;
    });
  }

  Future<void> _send() async {
    final file = _file;
    final text = _reply.text.trim();
    if ((text.isEmpty && file == null) || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final failed = await ref
          .read(helpdeskApiProvider)
          .addComment(
            widget.ticketId,
            // A reply with only a file still needs a line to sit under.
            text.isEmpty ? file!.name : text,
            files: [?file],
          );
      _reply.clear();
      _file = null;
      if (failed > 0) {
        ref
            .read(toastProvider.notifier)
            .show('Reply Sent, But The File Did Not Upload.');
      }
      ref.invalidate(ticketCommentsProvider(widget.ticketId));
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _change(Ticket ticket, TicketStatus target) async {
    final closing = target == TicketStatus.canceled;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(closing ? 'Close This Ticket?' : 'Mark As Resolved?'),
        content: Text(
          closing
              ? 'The Ticket Will Be Closed And No Longer Worked On.'
              : 'Tell Everyone The Problem Is Solved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not Now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(closing ? 'Close Ticket' : 'Resolve'),
          ),
        ],
      ),
    );
    if (sure != true || _changing) return;
    setState(() {
      _changing = true;
      _error = null;
    });
    try {
      await ref.read(helpdeskApiProvider).changeStatus(ticket.id, target);
      ref
          .read(toastProvider.notifier)
          .show(closing ? 'Ticket Closed' : 'Ticket Resolved');
      ref.invalidate(ticketProvider(ticket.id));
      ref.invalidate(ticketsProvider);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(ticketCommentsProvider(widget.ticketId));
    ref.invalidate(ticketProvider(widget.ticketId));
    await ref.read(ticketProvider(widget.ticketId).future);
  }

  @override
  Widget build(BuildContext context) {
    final ticket = ref.watch(ticketProvider(widget.ticketId));
    final comments = ref.watch(ticketCommentsProvider(widget.ticketId));
    final selfId = ref.watch(sessionProvider)?.user.id;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(
            title: 'Ticket',
            subtitle: ticket.value?.code,
            onBack: () => context.pop(),
          ),
          Expanded(
            child: ticket.when(
              data: (t) => RefreshIndicator(
                color: AppColors.brandStrong,
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.screen,
                    AppSpace.x6,
                    AppSpace.screen,
                    AppSpace.x16,
                  ),
                  children: [
                    _Summary(ticket: t),
                    if (t.allowedStatuses.any(
                      (s) =>
                          s == TicketStatus.resolved ||
                          s == TicketStatus.canceled,
                    )) ...[
                      const SizedBox(height: AppSpace.x12),
                      _CloseActions(
                        ticket: t,
                        busy: _changing,
                        onChange: (target) => _change(t, target),
                      ),
                    ],
                    const SizedBox(height: AppSpace.x18),
                    const EyebrowLabel('Conversation'),
                    const SizedBox(height: AppSpace.x10),
                    _Thread(comments: comments, selfId: selfId),
                  ],
                ),
              ),
              error: (error, _) => ErrorStateCard(
                failure: error is ApiFailure ? error : const ApiUnknown(),
                onRetry: () => ref.invalidate(ticketProvider(widget.ticketId)),
              ),
              loading: () => ListView(
                padding: const EdgeInsets.all(AppSpace.screen),
                children: const [AppCard.skeleton(height: 180)],
              ),
            ),
          ),
          if (ticket.hasValue)
            _Composer(
              controller: _reply,
              file: _file,
              sending: _sending,
              error: _error,
              onAttach: _attach,
              onRemoveFile: () => setState(() => _file = null),
              onSend: _send,
            ),
        ],
      ),
    );
  }
}

/// Resolve and Close, offered only when the server says this person may.
class _CloseActions extends StatelessWidget {
  const _CloseActions({
    required this.ticket,
    required this.busy,
    required this.onChange,
  });

  final Ticket ticket;
  final bool busy;
  final ValueChanged<TicketStatus> onChange;

  @override
  Widget build(BuildContext context) {
    final canResolve = ticket.allowedStatuses.contains(TicketStatus.resolved);
    final canClose = ticket.allowedStatuses.contains(TicketStatus.canceled);
    return Row(
      children: [
        if (canResolve)
          Expanded(
            child: AppButton(
              label: busy ? 'Please Wait…' : 'Resolve',
              icon: Icons.check_circle_outline,
              compact: true,
              onPressed: busy ? null : () => onChange(TicketStatus.resolved),
            ),
          ),
        if (canResolve && canClose) const SizedBox(width: AppSpace.x10),
        if (canClose)
          Expanded(
            child: AppButton(
              label: 'Close Ticket',
              icon: Icons.highlight_off,
              compact: true,
              tone: AppButtonTone.outlinedDanger,
              onPressed: busy ? null : () => onChange(TicketStatus.canceled),
            ),
          ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.ticket});

  final Ticket ticket;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      if (ticket.typeTitle != null) ('Type', ticket.typeTitle!),
      ('Priority', ticket.priority.label),
      if (ticket.raisedOn != null) ('Forwarded To', ticket.raisedOn!),
      if (ticket.ownerName != null) ('Raised By', ticket.ownerName!),
      if (ticket.assignedTo.isNotEmpty)
        ('Assigned To', ticket.assignedTo.join(', ')),
      if (ticket.createdDate != null)
        ('Raised On', _date.format(ticket.createdDate!)),
      if (ticket.deadline != null) ('Deadline', _date.format(ticket.deadline!)),
      if (ticket.resolvedDate != null)
        ('Resolved On', _date.format(ticket.resolvedDate!)),
    ];

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusChip(ticket.status.label, tone: ticket.status.tone),
              const SizedBox(width: AppSpace.x8),
              StatusChip(
                '${ticket.priority.label} Priority',
                tone: ticket.priority.tone,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.x12),
          Text(ticket.title, style: AppText.appBarTitle.copyWith(fontSize: 20)),
          if (ticket.description.isNotEmpty) ...[
            const SizedBox(height: AppSpace.x8),
            Text(ticket.description, style: AppText.body),
          ],
          if (ticket.attachments.isNotEmpty) ...[
            const SizedBox(height: AppSpace.x12),
            TicketAttachmentStrip(files: ticket.attachments),
          ],
          const SizedBox(height: AppSpace.x14),
          const Divider(height: 1, color: AppColors.line2),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.x10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(
                      label,
                      style: AppText.meta.copyWith(color: AppColors.ink4),
                    ),
                  ),
                  Expanded(child: Text(value, style: AppText.body)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Thread extends StatelessWidget {
  const _Thread({required this.comments, required this.selfId});

  final AsyncValue<List<TicketComment>> comments;
  final int? selfId;

  @override
  Widget build(BuildContext context) {
    final list = comments.value;
    if (list == null) {
      if (comments.hasError) {
        return Text(
          comments.error is ApiFailure
              ? (comments.error as ApiFailure).message
              : 'Could Not Load The Conversation.',
          style: AppText.meta.copyWith(color: AppColors.danger),
        );
      }
      return const AppCard.skeleton(height: 72);
    }
    if (list.isEmpty) {
      return Text(
        'No replies yet. Add a note below.',
        style: AppText.body.copyWith(color: AppColors.ink3),
      );
    }
    return Column(
      children: [
        for (final comment in list) ...[
          _Bubble(comment: comment, mine: comment.authorId == selfId),
          const SizedBox(height: AppSpace.x10),
        ],
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.comment, required this.mine});

  final TicketComment comment;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final date = comment.date;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: Container(
          padding: const EdgeInsets.all(AppSpace.x12),
          decoration: BoxDecoration(
            color: mine ? AppColors.brandTint : AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.tile),
            border: Border.all(
              color: mine ? AppColors.brandTintBorder : AppColors.line,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  mine ? 'You' : comment.authorName ?? 'Someone',
                  if (date != null) _stamp.format(date),
                ].join(' · '),
                style: AppText.meta.copyWith(color: AppColors.ink4),
              ),
              const SizedBox(height: AppSpace.x4),
              Text(comment.text, style: AppText.body),
              if (comment.attachments.isNotEmpty) ...[
                const SizedBox(height: AppSpace.x8),
                TicketAttachmentStrip(files: comment.attachments),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.file,
    required this.sending,
    required this.onAttach,
    required this.onRemoveFile,
    required this.onSend,
    this.error,
  });

  final TextEditingController controller;
  final PickedAttachment? file;
  final bool sending;
  final VoidCallback onAttach;
  final VoidCallback onRemoveFile;
  final VoidCallback onSend;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.line2)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.screen,
            AppSpace.x10,
            AppSpace.x10,
            AppSpace.x10,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.x6),
                  child: Text(
                    error!,
                    style: AppText.meta.copyWith(color: AppColors.danger),
                  ),
                ),
              if (file != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.x6),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.attach_file,
                        size: 16,
                        color: AppColors.ink3,
                      ),
                      const SizedBox(width: AppSpace.x4),
                      Expanded(
                        child: Text(
                          file!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.meta.copyWith(color: AppColors.ink2),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Remove Attachment',
                        excludeSemantics: true,
                        child: Pressable(
                          onTap: onRemoveFile,
                          child: const SizedBox(
                            width: kMinHitTarget,
                            height: 32,
                            child: Icon(
                              Icons.close,
                              size: 18,
                              color: AppColors.ink3,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Semantics(
                    button: true,
                    label: 'Attach A File',
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: sending ? null : onAttach,
                      child: const SizedBox(
                        width: kMinHitTarget,
                        height: kMinHitTarget,
                        child: Icon(Icons.attach_file, color: AppColors.ink3),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      style: AppText.body.copyWith(fontSize: 14),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: AppColors.bg,
                        hintText: 'Write A Reply',
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.x14,
                          vertical: AppSpace.x12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppRadii.field),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.x6),
                  Semantics(
                    button: true,
                    label: 'Send Reply',
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: sending ? null : onSend,
                      child: SizedBox(
                        width: kMinHitTarget,
                        height: kMinHitTarget,
                        child: Icon(
                          Icons.send_rounded,
                          color: sending
                              ? AppColors.ink4
                              : AppColors.brandStrong,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
