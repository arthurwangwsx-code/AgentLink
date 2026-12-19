import '../domain/content_reference.dart';
import '../remote/preview_file_reader.dart';
import '../remote/preview_web_reader.dart';
import 'connection_controller.dart';

/// A file preview needs read access only. Local snapshots never resolve links
/// against a host or an arbitrary local filesystem path.
abstract interface class FilePreviewOrigin {
  bool get active;
  String? get hostLabel;
  Future<PreviewFile> read(
    FileReference item,
    PreviewCancellation cancellation,
  );
  ContentPreviewSource? inside(String path);
}

/// Captures the origin before a modal opens or any asynchronous work starts.
class ContentPreviewSource implements FilePreviewOrigin {
  const ContentPreviewSource({
    required this.connection,
    this.hostKey,
    this.root,
    this.chatFile = false,
    this.directory,
    this.isCurrent,
    this.reader = const PreviewFileReader(),
  });

  final ConnectionController connection;
  final String? hostKey;
  final String? root;
  final bool chatFile;
  final String? directory;
  final bool Function()? isCurrent;
  final PreviewFileReader reader;

  @override
  bool get active => isCurrent?.call() ?? true;

  @override
  String? get hostLabel {
    final key = hostKey;
    return key == null || key.isEmpty
        ? null
        : connection.resolveHost(key)?.displayLabel;
  }

  @override
  ContentPreviewSource inside(String filePath) => ContentPreviewSource(
    connection: connection,
    hostKey: hostKey,
    root: root,
    chatFile: chatFile,
    directory: filePath.substring(0, filePath.lastIndexOf('/') + 1),
    isCurrent: isCurrent,
    reader: reader,
  );

  bool canReadWeb(WebReference reference) {
    final host = connection.resolveHost(hostKey);
    return active &&
        !connection.isDemoMode &&
        host != null &&
        host.fingerprint.isNotEmpty &&
        PreviewWebReader.supports(reference);
  }

  Future<String> readWeb(
    WebReference reference,
    PreviewCancellation cancellation,
  ) async {
    final host = connection.resolveHost(hostKey);
    if (host == null || !canReadWeb(reference) || cancellation.cancelled) {
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    final credential = await connection.credentialForHost(host);
    if (!active ||
        cancellation.cancelled ||
        connection.resolveHost(hostKey)?.poolKey != host.poolKey) {
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    return const PreviewWebReader().read(
      transport: connection.transports.resolve(host.transport),
      host: host,
      credential: credential,
      reference: reference,
      cancellation: cancellation,
    );
  }

  @override
  Future<PreviewFile> read(
    FileReference item,
    PreviewCancellation cancellation,
  ) async {
    final key = hostKey;
    final path = item.resolveAgainst(directory);
    // A tapped chat reference authorizes only its target, never the host root.
    final accessRoot = chatFile ? path : root;
    if (key == null ||
        key.isEmpty ||
        accessRoot == null ||
        path == null ||
        !active ||
        cancellation.cancelled) {
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    final host = connection.resolveHost(key);
    if (host == null || host.fingerprint.isEmpty || connection.isDemoMode) {
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    final credential = await connection.credentialForHost(host);
    if (!active ||
        cancellation.cancelled ||
        connection.resolveHost(key)?.poolKey != host.poolKey) {
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    return reader.read(
      transport: connection.transports.resolve(host.transport),
      host: host,
      credential: credential,
      root: accessRoot,
      path: path,
      cancellation: cancellation,
    );
  }
}
