import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/attachment.dart';
import '../../core/theme/tokens.dart';
import '../attachment_picker.dart';
import 'app_card.dart';
import 'app_primitives.dart';
import 'pressable.dart';

/// A row that attaches one file to a form: tap to choose, tap the cross to drop.
///
/// [error] is the server's message for the field; a file that is too large is
/// caught here before it is sent.
class AttachmentField extends ConsumerStatefulWidget {
  const AttachmentField({
    super.key,
    required this.file,
    required this.onChanged,
    this.required = false,
    this.error,
  });

  final PickedAttachment? file;
  final ValueChanged<PickedAttachment?> onChanged;
  final bool required;
  final String? error;

  @override
  ConsumerState<AttachmentField> createState() => _AttachmentFieldState();
}

class _AttachmentFieldState extends ConsumerState<AttachmentField> {
  String? _problem;

  Future<void> _pick() async {
    final PickedAttachment? picked;
    try {
      picked = await ref.read(attachmentPickerProvider).pick();
    } on Exception {
      if (mounted) setState(() => _problem = 'Could not open your files.');
      return;
    }
    if (picked == null || !mounted) return;
    if (picked.size > PickedAttachment.maxBytes) {
      setState(() => _problem = 'That file is over 10 MB. Choose a smaller one.');
      return;
    }
    setState(() => _problem = null);
    widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final message = _problem ?? widget.error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: file == null
              ? 'Add an attachment'
              : 'Attachment ${file.name}, tap to replace',
          excludeSemantics: true,
          child: AppCard(
            onTap: _pick,
            borderColor: message == null
                ? AppColors.cardBorder
                : AppColors.danger,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EyebrowLabel(
                        widget.required
                            ? 'Attachment · required'
                            : 'Attachment · optional',
                      ),
                      const SizedBox(height: AppSpace.x6),
                      Text(
                        file?.name ?? 'Add a photo or PDF',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(
                          fontSize: 14,
                          color: file == null ? AppColors.ink4 : AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                if (file == null)
                  const Icon(
                    Icons.attach_file,
                    size: 20,
                    color: AppColors.brandStrong,
                  )
                else
                  Semantics(
                    button: true,
                    label: 'Remove attachment',
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: () {
                        setState(() => _problem = null);
                        widget.onChanged(null);
                      },
                      child: const SizedBox(
                        width: kMinHitTarget,
                        height: kMinHitTarget,
                        child: Icon(Icons.close, size: 20, color: AppColors.ink3),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (message != null) ...[
          const SizedBox(height: AppSpace.x6),
          Text(
            message,
            style: AppText.meta.copyWith(color: AppColors.danger),
          ),
        ],
      ],
    );
  }
}
