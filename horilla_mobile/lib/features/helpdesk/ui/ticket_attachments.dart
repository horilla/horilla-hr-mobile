import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session.dart';
import '../../../core/theme/tokens.dart';
import '../../../shared/widgets/pressable.dart';
import '../../../shared/widgets/toast.dart';
import '../../announcements/data/announcements_api.dart';
import '../data/ticket_models.dart';

/// A row of thumbnails that scrolls sideways; tap one to view it, with a way to save it.
class TicketAttachmentStrip extends ConsumerWidget {
  const TicketAttachmentStrip({super.key, required this.files});

  final List<TicketAttachment> files;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(sessionProvider)?.host ?? '';
    final urls = [for (final file in files) file.resolve(host)];
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: files.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpace.x8),
        itemBuilder: (context, i) => _Tile(
          file: files[i],
          url: urls[i],
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) =>
                  AttachmentViewer(files: files, urls: urls, initialIndex: i),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({required this.file, required this.url, required this.onTap});

  final TicketAttachment file;
  final String url;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget body;
    if (file.isImage) {
      final bytes = ref.watch(attachmentBytesProvider(url));
      body = switch (bytes) {
        AsyncData(:final value) => Image.memory(
          value,
          fit: BoxFit.cover,
          width: 120,
          height: 96,
          // A login redirect answers 200 with HTML, which will not decode.
          errorBuilder: (_, _, _) => _FileFace(name: file.name),
        ),
        AsyncError() => _FileFace(name: file.name),
        _ => const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      };
    } else {
      body = _FileFace(name: file.name);
    }

    return Semantics(
      button: true,
      label: 'Open ${file.name}',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: 120,
          height: 96,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.bg2,
            borderRadius: BorderRadius.circular(AppRadii.tile),
            border: Border.all(color: AppColors.line),
          ),
          child: body,
        ),
      ),
    );
  }
}

class _FileFace extends StatelessWidget {
  const _FileFace({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpace.x10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(_iconFor(name), size: 28, color: AppColors.ink3),
          const SizedBox(height: AppSpace.x6),
          Text(
            name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: AppText.meta.copyWith(fontSize: 11, color: AppColors.ink2),
          ),
        ],
      ),
    );
  }
}

IconData _iconFor(String name) {
  final extension = _extension(name);
  return switch (extension) {
    'pdf' => Icons.picture_as_pdf_outlined,
    'doc' || 'docx' => Icons.description_outlined,
    'jpg' || 'jpeg' || 'png' || 'svg' => Icons.image_outlined,
    'mp3' || 'm4a' => Icons.audiotrack_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// Full-screen view of the attachments, swiping between them, with a save button.
class AttachmentViewer extends ConsumerStatefulWidget {
  const AttachmentViewer({
    super.key,
    required this.files,
    required this.urls,
    required this.initialIndex,
  });

  final List<TicketAttachment> files;
  final List<String> urls;
  final int initialIndex;

  @override
  ConsumerState<AttachmentViewer> createState() => _AttachmentViewerState();
}

class _AttachmentViewerState extends ConsumerState<AttachmentViewer> {
  late final PageController _pages = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  bool _saving = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    final file = widget.files[_index];
    final toast = ref.read(toastProvider.notifier);
    setState(() => _saving = true);
    try {
      final bytes = await ref.read(
        attachmentBytesProvider(widget.urls[_index]).future,
      );
      final extension = _extension(file.name);
      final base = extension.isEmpty
          ? file.name
          : file.name.substring(0, file.name.length - extension.length - 1);
      await FileSaver.instance.saveFile(
        name: base,
        bytes: bytes,
        fileExtension: extension,
        mimeType: MimeType.other,
      );
      toast.show('Saved ${file.name}');
    } on Object {
      toast.show('Could Not Download The File.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.files[_index];
    return Scaffold(
      backgroundColor: AppColors.ink,
      appBar: AppBar(
        backgroundColor: AppColors.ink,
        foregroundColor: AppColors.surface,
        elevation: 0,
        title: Text(
          widget.files.length > 1
              ? '${file.name}  (${_index + 1}/${widget.files.length})'
              : file.name,
          overflow: TextOverflow.ellipsis,
          style: AppText.body.copyWith(color: AppColors.surface, fontSize: 14),
        ),
        actions: [
          IconButton(
            tooltip: 'Download',
            onPressed: _saving ? null : _download,
            icon: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.surface,
                    ),
                  )
                : const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.files.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => _Page(
          file: widget.files[i],
          url: widget.urls[i],
          onDownload: _saving ? null : _download,
        ),
      ),
    );
  }
}

class _Page extends ConsumerWidget {
  const _Page({
    required this.file,
    required this.url,
    required this.onDownload,
  });

  final TicketAttachment file;
  final String url;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (file.isImage) {
      final bytes = ref.watch(attachmentBytesProvider(url));
      return switch (bytes) {
        AsyncData(:final value) => InteractiveViewer(
          maxScale: 5,
          child: Center(
            child: Image.memory(
              value,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  _NoPreview(file: file, onDownload: onDownload),
            ),
          ),
        ),
        AsyncError() => _NoPreview(file: file, onDownload: onDownload),
        _ => const Center(
          child: CircularProgressIndicator(color: AppColors.surface),
        ),
      };
    }
    return _NoPreview(file: file, onDownload: onDownload);
  }
}

/// Documents cannot be drawn inside the app, so they are offered for download.
class _NoPreview extends StatelessWidget {
  const _NoPreview({required this.file, required this.onDownload});

  final TicketAttachment file;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.x28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_iconFor(file.name), size: 64, color: AppColors.surface),
            const SizedBox(height: AppSpace.x12),
            Text(
              file.name,
              textAlign: TextAlign.center,
              style: AppText.body.copyWith(color: AppColors.surface),
            ),
            const SizedBox(height: AppSpace.x6),
            Text(
              'This File Cannot Be Previewed. Download It To Open It.',
              textAlign: TextAlign.center,
              style: AppText.meta.copyWith(color: AppColors.onDark2),
            ),
            const SizedBox(height: AppSpace.x20),
            FilledButton.icon(
              onPressed: onDownload,
              icon: const Icon(Icons.download_rounded),
              label: const Text('Download'),
            ),
          ],
        ),
      ),
    );
  }
}
