import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'remote_fs_service.dart';

enum PreviewFailure {
  unavailable,
  outsideWorkspace,
  missing,
  denied,
  unsupported,
  tooLarge,
}

enum PreviewFileKind { text, markdown, image, document, directory }

final class PreviewFileException implements Exception {
  const PreviewFileException(this.failure);
  final PreviewFailure failure;
}

final class PreviewFile {
  const PreviewFile(this.path, this.kind, this.bytes, {this.truncated = false});

  final String path;
  final PreviewFileKind kind;
  final Uint8List bytes;
  final bool truncated;

  String get text {
    // Omit a partial character at a byte-limited UTF-8 boundary.
    final decoded = utf8.decode(bytes, allowMalformed: true);
    return truncated && decoded.endsWith('\uFFFD')
        ? decoded.substring(0, decoded.length - 1)
        : decoded;
  }
}

/// Cancels one preview channel without disturbing the shared SSH connection.
final class PreviewCancellation {
  final _signal = Completer<void>();

  bool get cancelled => _signal.isCompleted;
  Future<void> get whenCancelled => _signal.future;

  void cancel() {
    if (!cancelled) _signal.complete();
  }
}

class PreviewFileReader {
  const PreviewFileReader({this.sourceOnly=false});
  final bool sourceOnly;

  static const textLimit = RemoteFsService.defaultTextPreviewCapBytes;
  static const imageLimit = RemoteFsService.defaultImagePreviewCapBytes;
  static const documentLimit = 25 * 1024 * 1024;
  static const timeout = RemoteFsService.commandTimeout;

  static const _imageExtensions = {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'};
  static const _documentExtensions = {
    'pdf',
    'doc',
    'docx',
    'ppt',
    'pptx',
    'xls',
    'xlsx',
    'rtf',
  };
  static const _blockedExtensions = {'html', 'htm', 'svg', 'svgz'};

  Future<PreviewFile> read({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required String root,
    required String path,
    required PreviewCancellation cancellation,
  }) async {
    if (cancellation.cancelled) {
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    final filename = path.split('/').last;
    final ext = filename.contains('.')
        ? filename.split('.').last.toLowerCase()
        : '';
    final kind = _imageExtensions.contains(ext)
        ? PreviewFileKind.image
        : _documentExtensions.contains(ext)
        ? PreviewFileKind.document
        : const {'md', 'markdown'}.contains(ext)
        ? PreviewFileKind.markdown
        : PreviewFileKind.text;
    final limit = switch (kind) {
      PreviewFileKind.image => imageLimit,
      PreviewFileKind.document => documentLimit,
      _ => textLimit,
    };
    // The program is fixed. Only its positional arguments carry request data.
    final command =
        'python3 -I -c ${posixShellQuote(_readProgram)} '
        '${posixShellQuote(root)} ${posixShellQuote(path)} ${limit + 1}';
    final result = await readPreviewCommand(
      transport: transport,
      host: host,
      credential: credential,
      command: command,
      maxBytes: limit + 1,
      cancellation: cancellation,
    );
    switch (result.exitCode) {
      case 0:
        break;
      case 20:
        final resolved = utf8.decode(result.bytes);
        if (!resolved.startsWith('/') ||
            resolved.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
          throw const PreviewFileException(PreviewFailure.unsupported);
        }
        return PreviewFile(resolved, PreviewFileKind.directory, Uint8List(0));
      case 21:
        throw const PreviewFileException(PreviewFailure.outsideWorkspace);
      case 22:
        throw const PreviewFileException(PreviewFailure.missing);
      case 23:
        throw const PreviewFileException(PreviewFailure.denied);
      case 24:
      case 127:
        throw const PreviewFileException(PreviewFailure.unsupported);
      default:
        throw const PreviewFileException(PreviewFailure.unavailable);
    }

    if (_blockedExtensions.contains(ext) && (!sourceOnly || ext=="svgz")) {
      throw const PreviewFileException(PreviewFailure.unsupported);
    }
    final bytes = result.bytes;
    final truncated = bytes.length > limit;
    if (truncated &&
        (kind == PreviewFileKind.image || kind == PreviewFileKind.document)) {
      throw const PreviewFileException(PreviewFailure.tooLarge);
    }
    final data = Uint8List.sublistView(
      bytes,
      0,
      truncated ? limit : bytes.length,
    );
    if (!_matchesKind(kind, ext, data)) {
      throw const PreviewFileException(PreviewFailure.unsupported);
    }
    return PreviewFile(path, kind, data, truncated: truncated);
  }

  static bool _matchesKind(
    PreviewFileKind kind,
    String extension,
    Uint8List data,
  ) {
    bool starts(List<int> prefix) =>
        data.length >= prefix.length &&
        List.generate(
          prefix.length,
          (i) => data[i],
        ).everyIndexed((index, byte) => byte == prefix[index]);

    return switch (extension) {
      'pdf' => starts(ascii.encode('%PDF-')),
      'png' => starts([137, 80, 78, 71, 13, 10, 26, 10]),
      'jpg' || 'jpeg' => starts([255, 216, 255]),
      'gif' => starts(ascii.encode('GIF87a')) || starts(ascii.encode('GIF89a')),
      'bmp' => starts(ascii.encode('BM')),
      'webp' =>
        data.length >= 12 &&
            starts(ascii.encode('RIFF')) &&
            ascii.decode(data.sublist(8, 12), allowInvalid: true) == 'WEBP',
      'docx' || 'xlsx' || 'pptx' => starts([80, 75, 3, 4]),
      'doc' || 'xls' || 'ppt' => starts([208, 207, 17, 224, 161, 177, 26, 225]),
      'rtf' => starts(ascii.encode(r'{\rtf')),
      _ =>
        (kind == PreviewFileKind.text || kind == PreviewFileKind.markdown) &&
            _isText(data),
    };
  }

  static bool _isText(Uint8List data) {
    // Reject binary control bytes and validate UTF-8, including a bounded prefix
    // which may end partway through the final character.
    if (data.any(
      (byte) =>
          byte < 32 && byte != 9 && byte != 10 && byte != 12 && byte != 13,
    )) {
      return false;
    }
    if (data.length < textLimit) {
      try {
        utf8.decode(data);
      } on FormatException {
        return false;
      }
      return true;
    }
    final decoder = utf8.decoder.startChunkedConversion(_DiscardStrings());
    try {
      decoder.add(data);
      return true;
    } on FormatException {
      return false;
    }
  }

  // dir-relative opens with O_NOFOLLOW bind the read to checked objects. Never
  // open a FIFO in blocking mode or decode remote data as shell instructions.
  static String exportCommand(String path, String action) =>
      'python3 -I -c ${posixShellQuote(_readProgram)} ${posixShellQuote(path)} ${posixShellQuote(path)} 0 ${posixShellQuote(action)}';

  static const _readProgram = r'''
import os, stat, sys
root, path, limit = sys.argv[1:4]
protected = {".ssh", ".gnupg", ".aws", ".kube", ".git", ".env", ".netrc", ".npmrc"}
def checked(path):
    return any(part in protected or part.startswith(".env.") for part in path.split("/"))
try:
    if not os.path.isabs(root) or not os.path.isabs(path):
        sys.exit(21)
    root, canonical = os.path.realpath(root), os.path.realpath(path)
    if root == "/" or os.path.commonpath((root, canonical)) != root:
        sys.exit(21)
    if checked(path) or checked(canonical):
        sys.exit(23)
    dirs = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW
    parts = canonical.strip("/").split("/")
    fd = os.open("/", dirs)
    for part in parts[:-1]:
        child = os.open(part, dirs, dir_fd=fd)
        os.close(fd)
        fd = child
    info = os.stat(parts[-1], dir_fd=fd, follow_symlinks=False)
    action = sys.argv[4] if len(sys.argv)>4 else "preview"
    if action == "info":
        import pwd
        print(stat.filemode(info.st_mode), pwd.getpwuid(info.st_uid).pw_name, info.st_size, sep="  ")
        if os.path.islink(path): print("→", canonical)
        sys.exit(0)
    if action == "size" and stat.S_ISDIR(info.st_mode):
        total = 0
        def fail(error): raise error
        for base, dirs, files in os.walk(canonical, onerror=fail):
            dirs[:] = [d for d in dirs if not checked(d)]
            for name in files:
                if checked(name): continue
                st = os.lstat(os.path.join(base, name))
                if stat.S_ISREG(st.st_mode): total += st.st_size
        print(total, "bytes")
        sys.exit(0)
    if stat.S_ISDIR(info.st_mode):
        sys.stdout.buffer.write(os.fsencode(canonical))
        sys.exit(20)
    if not stat.S_ISREG(info.st_mode):
        sys.exit(24)
    file = os.open(parts[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
    actual = os.fstat(file)
    if not stat.S_ISREG(actual.st_mode) or (actual.st_dev, actual.st_ino) != (info.st_dev, info.st_ino):
        sys.exit(24)
    os.close(fd)
    with os.fdopen(file, "rb") as stream:
        if action=="archive":
            import itertools, tarfile, zipfile
            if zipfile.is_zipfile(stream):
                names = zipfile.ZipFile(stream).namelist()
            else:
                stream.seek(0)
                names = (x.name for x in tarfile.open(fileobj=stream, mode="r|*"))
            for i, name in enumerate(itertools.islice(names, 501)):
                print(name[:300] if i<500 else "...")
            sys.exit(0)
        remaining = actual.st_size if action=="download" else int(limit)
        while remaining:
            data = stream.read(min(65536, remaining))
            if not data:
                if action=="download": sys.exit(24)
                break
            sys.stdout.buffer.write(data)
            remaining -= len(data)
except FileNotFoundError:
    sys.exit(22)
except PermissionError:
    sys.exit(23)
except (OSError, ValueError, AttributeError):
    sys.exit(24)
''';
}

class _DiscardStrings implements Sink<String> {
  @override
  void add(String data) {}

  @override
  void close() {}
}

extension on List<int> {
  bool everyIndexed(bool Function(int index, int value) test) {
    for (var i = 0; i < length; i++) {
      if (!test(i, this[i])) return false;
    }
    return true;
  }
}

typedef PreviewCommandResult = ({int? exitCode, Uint8List bytes});

Future<PreviewCommandResult> readPreviewCommand({
  required ChatTransport transport,
  required HostProfile host,
  required AuthCredential credential,
  required String command,
  required int maxBytes,
  required PreviewCancellation cancellation,
}) async {
  if (cancellation.cancelled) {
    throw const PreviewFileException(PreviewFailure.unavailable);
  }
  final output = BytesBuilder(copy: false);
  final streamDone = Completer<void>();
  TransportChannel? channel;
  StreamSubscription<Uint8List>? subscription;
  StreamSubscription<Uint8List>? errors;
  var pastLimit = false;
  var ended = false;

  Future<PreviewCommandResult> receive() async {
    final opened = await transport.openCommand(host, credential, command);
    if (ended || cancellation.cancelled) {
      await opened.close();
      throw const PreviewFileException(PreviewFailure.unavailable);
    }
    channel = opened;
    subscription = opened.stdout.listen(
      (chunk) {
        final remaining = maxBytes - output.length;
        if (chunk.length > remaining) {
          pastLimit = true;
          if (!streamDone.isCompleted) streamDone.complete();
          return;
        }
        if (!pastLimit) output.add(chunk);
      },
      onError: (Object error, StackTrace stack) {
        if (!streamDone.isCompleted) streamDone.completeError(error, stack);
      },
      onDone: () {
        if (!streamDone.isCompleted) streamDone.complete();
      },
    );
    errors = opened.stderr.listen((_) {}, onError: (Object _) {});
    final done = opened.done.then((_) {});
    // Observe the channel even if the hard cap wins the race.
    final completed = Future.wait<void>([streamDone.future, done]);
    await Future.any<void>([streamDone.future, completed]);
    if (pastLimit) throw const PreviewFileException(PreviewFailure.tooLarge);
    await completed;

    return (exitCode: opened.exitCode, bytes: output.takeBytes());
  }

  try {
    return await Future.any([
      receive(),
      cancellation.whenCancelled.then<PreviewCommandResult>((_) {
        throw const PreviewFileException(PreviewFailure.unavailable);
      }),
    ]).timeout(PreviewFileReader.timeout);
  } finally {
    ended = true;
    // Detach listeners before closing so delayed events cannot update the result.
    await subscription?.cancel();
    await errors?.cancel();
    if (!streamDone.isCompleted) streamDone.complete();
    await channel?.close();
  }
}
