import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../domain/attachment_models.dart';
import '../../domain/content_reference.dart';
import '../../remote/preview_file_reader.dart';
import '../../state/content_preview_source.dart';
import '../files/catalog.dart';
import 'content_preview.dart';

Future<void> previewAttachment(BuildContext c, ComposerAttachment a) =>
    showFilePreview(
      c,
      reference: FileReference(a.name, a.name),
      label: a.name,
      source: AttachmentOrigin(a, tr(c, '本地附件', 'Local attachment')),
    );

class AttachmentOrigin implements FilePreviewOrigin {
  const AttachmentOrigin(this.attachment, this.hostLabel);
  final ComposerAttachment attachment;
  @override
  final String hostLabel;
  @override
  bool get active => true;
  @override
  ContentPreviewSource? inside(String path) => null;
  @override
  Future<PreviewFile> read(
    FileReference item,
    PreviewCancellation cancellation,
  ) async {
    final bytes = attachment.bytes;
    if (bytes == null ||
        attachment.remote != null ||
        item.path != attachment.name ||
        cancellation.cancelled) {
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    final ext = attachment.name.split('.').last.toLowerCase();
    final kind = attachment.isImage
        ? PreviewFileKind.image
        : switch (ext) {
            'pdf' ||
            'doc' ||
            'docx' ||
            'ppt' ||
            'pptx' ||
            'xls' ||
            'xlsx' ||
            'rtf' => PreviewFileKind.document,
            'md' || 'markdown' => PreviewFileKind.markdown,
            _ => PreviewFileKind.text,
          };
    final cap = switch (kind) {
      PreviewFileKind.image => PreviewFileReader.imageLimit,
      PreviewFileKind.document => PreviewFileReader.documentLimit,
      _ => PreviewFileReader.textLimit,
    };
    if (kind == PreviewFileKind.image || kind == PreviewFileKind.document) {
      if (bytes.length > cap) {
        throw const PreviewFileException(PreviewFailure.tooLarge);
      }
      return PreviewFile(item.path, kind, bytes);
    }
    final slice = bytes.length > cap
        ? Uint8List.sublistView(bytes, 0, cap)
        : bytes;
    try {
      if (slice.contains(0)) throw const FormatException();
      if (bytes.length <= cap) {
        utf8.decode(slice);
      } else {
        const Utf8Decoder().startChunkedConversion(const _Discard()).add(slice);
      }
    } on FormatException {
      throw const PreviewFileException(PreviewFailure.unsupported);
    }
    return PreviewFile(item.path, kind, slice, truncated: bytes.length > cap);
  }
}

class _Discard implements Sink<String> {
  const _Discard();
  @override
  void add(String data) {}
  @override
  void close() {}
}
