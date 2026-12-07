/// A file chosen on the device, held until it is sent with a request.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';

class PickedAttachment {
  const PickedAttachment({required this.name, required this.bytes});

  /// Larger than this and a phone on mobile data sits on the upload for minutes.
  static const maxBytes = 10 * 1024 * 1024;

  final String name;
  final Uint8List bytes;

  int get size => bytes.length;

  /// Dio infers the content type from the file name.
  MultipartFile toMultipart() => MultipartFile.fromBytes(bytes, filename: name);
}

/// The body for a request that may carry a file.
///
/// Plain JSON when there is no file, so a request without one is sent exactly
/// as before; multipart only when a file goes with it.
Object requestBody(Map<String, dynamic> fields, PickedAttachment? file) {
  if (file == null) return fields;
  return FormData.fromMap({...fields, 'attachment': file.toMultipart()});
}
