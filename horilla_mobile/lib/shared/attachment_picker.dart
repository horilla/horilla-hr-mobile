/// Choosing a file from the device, behind a provider so tests can stand in.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/attachment.dart';

abstract class AttachmentPicker {
  /// Null when the person backs out without choosing.
  Future<PickedAttachment?> pick();
}

class DeviceAttachmentPicker implements AttachmentPicker {
  const DeviceAttachmentPicker();

  /// What an HR desk accepts as proof: a photo, a scan or a document.
  static const extensions = ['jpg', 'jpeg', 'png', 'pdf', 'doc', 'docx'];

  @override
  Future<PickedAttachment?> pick() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: extensions,
      withData: true,
    );
    final file = result?.files.firstOrNull;
    final bytes = file?.bytes;
    if (file == null || bytes == null) return null;
    return PickedAttachment(name: file.name, bytes: bytes);
  }
}

final attachmentPickerProvider = Provider<AttachmentPicker>(
  (ref) => const DeviceAttachmentPicker(),
);
