import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/api/attachment.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_filter_chip.dart';
import '../../../shared/widgets/app_inset_field.dart';
import '../../../shared/widgets/app_primitives.dart';
import '../../../shared/widgets/attachment_field.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../../shared/widgets/pressable.dart';
import '../../../shared/widgets/toast.dart';
import '../data/helpdesk_api.dart';
import '../data/ticket_models.dart';

const _maxFiles = 3;

/// Raise a ticket: what it is about, how urgent, and who should pick it up.
class TicketCreateScreen extends ConsumerStatefulWidget {
  const TicketCreateScreen({super.key});

  @override
  ConsumerState<TicketCreateScreen> createState() => _TicketCreateScreenState();
}

class _TicketCreateScreenState extends ConsumerState<TicketCreateScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  NamedOption? _type;
  TicketPriority _priority = TicketPriority.low;
  ForwardTo _forwardTo = ForwardTo.department;
  NamedOption? _target;
  final _files = <PickedAttachment>[];
  bool _busy = false;
  String? _error;
  final _fieldErrors = <String, String>{};

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  bool _validate() {
    _fieldErrors.clear();
    if (_title.text.trim().isEmpty) _fieldErrors['title'] = 'Add A Title.';
    if (_type == null) _fieldErrors['type'] = 'Choose A Ticket Type.';
    if (_target == null) _fieldErrors['target'] = 'Choose Who It Goes To.';
    if (_description.text.trim().isEmpty) {
      _fieldErrors['description'] = 'Describe The Problem.';
    }
    return _fieldErrors.isEmpty;
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_validate()) {
      setState(() {});
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(helpdeskApiProvider)
          .createTicket(
            TicketDraft(
              title: _title.text.trim(),
              description: _description.text.trim(),
              typeId: _type!.id,
              priority: _priority,
              forwardTo: _forwardTo,
              targetId: _target!.id,
            ),
            files: _files,
          );
      ref
          .read(toastProvider.notifier)
          .show(
            result.failedFiles == 0
                ? 'Ticket Raised'
                : 'Ticket Raised, But ${result.failedFiles} File(s) Did Not '
                      'Upload. Add Them In A Reply.',
          );
      if (mounted) context.pop(true);
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        if (failure is ApiValidation) {
          for (final entry in failure.fieldErrors.entries) {
            _fieldErrors[entry.key] = entry.value.first;
          }
        }
        _error = failure.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<NamedOption?> _pick(String title, List<NamedOption> options) {
    return showModalBottomSheet<NamedOption>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
          AppSpace.x20,
          0,
          AppSpace.x20,
          AppSpace.x20,
        ),
        children: [
          Text(title, style: AppText.appBarTitle.copyWith(fontSize: 18)),
          const SizedBox(height: AppSpace.x10),
          if (options.isEmpty)
            Text('Nothing To Choose From Yet.', style: AppText.body),
          for (final option in options)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(option.name, style: AppText.body),
              onTap: () => Navigator.of(sheet).pop(option),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(ticketOptionsProvider);
    final choices = options.value;
    final targets = _forwardTo == ForwardTo.department
        ? choices?.departments ?? const <NamedOption>[]
        : choices?.jobPositions ?? const <NamedOption>[];

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          AppTopBar(title: 'Raise A Ticket', onBack: () => context.pop()),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.screen,
                AppSpace.x6,
                AppSpace.screen,
                AppSpace.scrollBottom,
              ),
              children: [
                if (_error != null && _fieldErrors.isEmpty) ...[
                  _Banner(message: _error!),
                  const SizedBox(height: AppSpace.x14),
                ],
                if (options.hasError) ...[
                  _Banner(
                    message: options.error is ApiFailure
                        ? (options.error as ApiFailure).message
                        : 'Could Not Load The Ticket Choices.',
                  ),
                  const SizedBox(height: AppSpace.x14),
                ],
                AppInsetField(
                  label: 'Title',
                  controller: _title,
                  hintText: 'What Is The Problem In A Few Words?',
                  errorText: _fieldErrors['title'],
                ),
                const SizedBox(height: AppSpace.x14),
                _PickerRow(
                  label: 'Ticket Type',
                  value: _type?.name,
                  error: _fieldErrors['type'],
                  onTap: choices == null
                      ? null
                      : () async {
                          final picked = await _pick(
                            'Ticket Type',
                            choices.types,
                          );
                          if (picked != null) setState(() => _type = picked);
                        },
                ),
                const SizedBox(height: AppSpace.x18),
                const EyebrowLabel('Priority'),
                const SizedBox(height: AppSpace.x10),
                Wrap(
                  spacing: AppSpace.x8,
                  children: [
                    for (final priority in TicketPriority.values)
                      AppFilterChip(
                        label: priority.label,
                        selected: _priority == priority,
                        onTap: () => setState(() => _priority = priority),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.x18),
                const EyebrowLabel('Forward To'),
                const SizedBox(height: AppSpace.x10),
                Wrap(
                  spacing: AppSpace.x8,
                  children: [
                    for (final kind in ForwardTo.values)
                      AppFilterChip(
                        label: kind.label,
                        selected: _forwardTo == kind,
                        onTap: () => setState(() {
                          _forwardTo = kind;
                          _target = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpace.x10),
                _PickerRow(
                  label: _forwardTo.label,
                  value: _target?.name,
                  error: _fieldErrors['target'] ?? _fieldErrors['raised_on'],
                  onTap: choices == null
                      ? null
                      : () async {
                          final picked = await _pick(_forwardTo.label, targets);
                          if (picked != null) setState(() => _target = picked);
                        },
                ),
                const SizedBox(height: AppSpace.x18),
                AppCard(
                  borderColor: _fieldErrors['description'] == null
                      ? AppColors.cardBorder
                      : AppColors.danger,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const EyebrowLabel('Description'),
                      TextField(
                        controller: _description,
                        minLines: 3,
                        maxLines: 6,
                        maxLength: 255,
                        textCapitalization: TextCapitalization.sentences,
                        style: AppText.body.copyWith(fontSize: 14),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.only(top: 8),
                          hintText: 'Tell Us What Happened',
                        ),
                      ),
                    ],
                  ),
                ),
                if (_fieldErrors['description'] != null) ...[
                  const SizedBox(height: AppSpace.x6),
                  Text(
                    _fieldErrors['description']!,
                    style: AppText.meta.copyWith(color: AppColors.danger),
                  ),
                ],
                const SizedBox(height: AppSpace.x18),
                // One row per chosen file, plus an empty one to add more.
                for (var i = 0; i < _files.length; i++) ...[
                  AttachmentField(
                    file: _files[i],
                    onChanged: (file) => setState(() => _files.removeAt(i)),
                  ),
                  const SizedBox(height: AppSpace.x10),
                ],
                if (_files.length < _maxFiles)
                  AttachmentField(
                    key: ValueKey('add-${_files.length}'),
                    file: null,
                    onChanged: (file) {
                      if (file != null) setState(() => _files.add(file));
                    },
                  ),
                const SizedBox(height: AppSpace.x20),
                AppButton(
                  label: _busy ? 'Sending…' : 'Raise Ticket',
                  onPressed: _busy ? null : _submit,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.label,
    required this.value,
    required this.onTap,
    this.error,
  });

  final String label;
  final String? value;
  final VoidCallback? onTap;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: '$label, ${value ?? 'not chosen'}',
          excludeSemantics: true,
          child: Pressable(
            onTap: onTap,
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: kMinHitTarget),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.x14,
                vertical: AppSpace.x12,
              ),
              decoration: BoxDecoration(
                color: AppColors.bg2,
                borderRadius: BorderRadius.circular(AppRadii.field),
                border: Border.all(
                  color: error == null ? AppColors.bg2 : AppColors.danger,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EyebrowLabel(label),
                        const SizedBox(height: 2),
                        Text(
                          value ?? 'Choose',
                          style: AppText.body.copyWith(
                            color: value == null
                                ? AppColors.ink4
                                : AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: AppColors.ink3,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpace.x6),
          Text(error!, style: AppText.meta.copyWith(color: AppColors.danger)),
        ],
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpace.x12),
      decoration: BoxDecoration(
        color: AppColors.dangerBg,
        borderRadius: BorderRadius.circular(AppRadii.tile),
        border: Border.all(color: AppColors.dangerBorder),
      ),
      child: Text(
        message,
        style: AppText.body.copyWith(color: AppColors.danger),
      ),
    );
  }
}
