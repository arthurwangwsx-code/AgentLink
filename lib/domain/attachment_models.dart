import 'dart:convert';
import 'dart:typed_data';

enum AttachmentKind { image, file }

/// Pending attachment sitting in the composer tray before sending.
class ComposerAttachment {
  final String id;
  final AttachmentKind kind;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final String? localPath;
  final Uint8List? bytes;

  const ComposerAttachment({
    required this.id,
    required this.kind,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    this.localPath,
    this.bytes,
  });

  bool get isImage => kind == AttachmentKind.image;
}

/// Compressed, magic-byte-verified image ready to send inline over ACP / Codex / Claude.
class PreparedImage {
  final String name;
  final String mimeType;
  final Uint8List bytes;
  final int width;
  final int height;
  final String? localCachePath;

  const PreparedImage({
    required this.name,
    required this.mimeType,
    required this.bytes,
    required this.width,
    required this.height,
    this.localCachePath,
  });

  String get base64Data => base64Encode(bytes);
  String get dataUrl => 'data:$mimeType;base64,$base64Data';
}

/// Non-image file (or fallback image) staged on the remote host over reused SSH.
class StagedRemoteFile {
  final String name;
  final String remotePath;
  final int sizeBytes;
  final bool isImage;
  final String? localCachePath;

  const StagedRemoteFile({
    required this.name,
    required this.remotePath,
    required this.sizeBytes,
    this.isImage = false,
    this.localCachePath,
  });
}

/// Lightweight attachment metadata persisted inside `history.json` (never raw base64).
class MessageAttachmentRef {
  final AttachmentKind kind;
  final String name;
  final String mimeType;
  final int sizeBytes;
  final String? localPath;
  final String? remotePath;

  const MessageAttachmentRef({
    required this.kind,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    this.localPath,
    this.remotePath,
  });

  bool get isImage => kind == AttachmentKind.image;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'name': name,
    'mimeType': mimeType,
    'sizeBytes': sizeBytes,
    if (localPath != null) 'localPath': localPath,
    if (remotePath != null) 'remotePath': remotePath,
  };

  factory MessageAttachmentRef.fromJson(Map<String, dynamic> json) =>
      MessageAttachmentRef(
        kind: json['kind'] == 'image'
            ? AttachmentKind.image
            : AttachmentKind.file,
        name: json['name'] as String? ?? 'file',
        mimeType: json['mimeType'] as String? ?? 'application/octet-stream',
        sizeBytes: json['sizeBytes'] as int? ?? 0,
        localPath: json['localPath'] as String?,
        remotePath: json['remotePath'] as String?,
      );
}

class AgentTurnInput {
  final String text;
  final List<PreparedImage> inlineImages;
  final List<StagedRemoteFile> stagedFiles;

  const AgentTurnInput({
    required this.text,
    this.inlineImages = const [],
    this.stagedFiles = const [],
  });

  String get promptTextWithFileRefs {
    if (stagedFiles.isEmpty) return text;
    final lines = stagedFiles.map((f) => 'Attached file: ${f.remotePath}');
    final base = text.trim();
    if (base.isEmpty) return lines.join('\n');
    return '$base\n\n${lines.join('\n')}';
  }
}
