import 'dart:typed_data';

class WorkspaceRecord {
  final String id;
  final String hostKey;
  final String remotePath;
  final String displayName;
  final bool isPinned;
  final int lastUsedAtMs;

  const WorkspaceRecord({
    required this.id,
    required this.hostKey,
    required this.remotePath,
    this.displayName = '',
    this.isPinned = false,
    required this.lastUsedAtMs,
  });

  String get effectiveTitle {
    if (displayName.trim().isNotEmpty) return displayName.trim();
    final trimmed = remotePath.replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '/';
    final idx = trimmed.lastIndexOf('/');
    return idx >= 0 ? trimmed.substring(idx + 1) : trimmed;
  }

  WorkspaceRecord copyWith({
    String? displayName,
    bool? isPinned,
    int? lastUsedAtMs,
  }) => WorkspaceRecord(
    id: id,
    hostKey: hostKey,
    remotePath: remotePath,
    displayName: displayName ?? this.displayName,
    isPinned: isPinned ?? this.isPinned,
    lastUsedAtMs: lastUsedAtMs ?? this.lastUsedAtMs,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'hostKey': hostKey,
    'remotePath': remotePath,
    if (displayName.isNotEmpty) 'displayName': displayName,
    if (isPinned) 'isPinned': true,
    'lastUsedAtMs': lastUsedAtMs,
  };

  factory WorkspaceRecord.fromJson(Map<String, dynamic> json) =>
      WorkspaceRecord(
        id: json['id'] as String? ?? '',
        hostKey: json['hostKey'] as String? ?? '',
        remotePath: json['remotePath'] as String? ?? '/',
        displayName: json['displayName'] as String? ?? '',
        isPinned: json['isPinned'] == true,
        lastUsedAtMs: json['lastUsedAtMs'] as int? ?? 0,
      );
}

class RemoteFileEntry {
  final String name;
  final String path;
  final bool isDirectory;
  final int sizeBytes;
  final int modifiedAtMs;

  const RemoteFileEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.sizeBytes = 0,
    this.modifiedAtMs = 0,
  });

  bool get isHidden => name.startsWith('.');

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  bool get isImage => const {
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  }.contains(extension);

  bool get isMarkdown => extension == 'md' || extension == 'markdown';

  String get formattedSize {
    if (isDirectory) return '';
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class RemoteFilePreview {
  final RemoteFileEntry entry;
  final String? textContent;
  final Uint8List? imageBytes;
  final bool truncated;
  final int totalBytes;
  final String? errorMessage;

  const RemoteFilePreview({
    required this.entry,
    this.textContent,
    this.imageBytes,
    this.truncated = false,
    this.totalBytes = 0,
    this.errorMessage,
  });

  bool get isImage => imageBytes != null;
  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;
}
