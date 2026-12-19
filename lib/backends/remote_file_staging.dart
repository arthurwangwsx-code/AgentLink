import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/errors.dart';
import '../core/shell_quote.dart';
import '../domain/attachment_models.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';

/// Sanitizes an untrusted filename into a single safe leaf filename.
String sanitizeLeafFileName(String raw) {
  var name = raw.replaceAll('\\', '/').split('/').last;
  name = name.replaceAll(controlCharsPattern, '').trim();
  while (name.startsWith('.')) {
    name = name.substring(1);
  }
  name = name.replaceAll(RegExp(r'[^a-zA-Z0-9._\-\u4e00-\u9fff ]'), '_').trim();
  if (name.isEmpty || name == '.' || name == '..') {
    return 'attachment.bin';
  }
  if (name.length > 160) {
    final dot = name.lastIndexOf('.');
    if (dot > 0 && name.length - dot <= 16) {
      final ext = name.substring(dot);
      return '${name.substring(0, 160 - ext.length)}$ext';
    }
    return name.substring(0, 160);
  }
  return name;
}

/// Parses `Attached file: /path` lines back into user text + file paths for UI cards.
({String cleanText, List<String> paths}) splitAttachedFileLines(String raw) {
  final keep = <String>[];
  final paths = <String>[];
  for (final line in const LineSplitter().convert(raw)) {
    if (line.startsWith('Attached file: ')) {
      final p = line.substring('Attached file: '.length).trim();
      if (p.startsWith('/')) {
        paths.add(p);
        continue;
      }
    }
    keep.add(line);
  }
  return (cleanText: keep.join('\n').trim(), paths: paths);
}

/// Zero-SFTP remote file staging over the reused SSH `exec` channel.
/// Writes safely into `<cwd>/.agent-chat/uploads/` with `.gitignore`, mode 0600,
/// atomic `.part` rename, and collision suffixing.
class RemoteFileStaging {
  static const int maxFileBytes = 50 * 1024 * 1024;
  static const int _chunkBytes = 32 * 1024;
  static const Duration _timeout = Duration(minutes: 2);

  const RemoteFileStaging();

  Future<StagedRemoteFile> stageBytes({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required String cwd,
    required String fileName,
    required Uint8List bytes,
    bool isImage = false,
    String? localCachePath,
  }) async {
    if (!isValidAbsolutePosixPath(cwd)) {
      throw const LinkIssue('invalidAgent');
    }
    if (bytes.length > maxFileBytes) {
      throw const LinkIssue('fileTooLarge');
    }

    final safeName = sanitizeLeafFileName(fileName);
    final base = cwd.replaceFirst(RegExp(r'/+$'), '');
    final stemDot = safeName.lastIndexOf('.');
    final stem = stemDot > 0 ? safeName.substring(0, stemDot) : safeName;
    final ext = stemDot > 0 ? safeName.substring(stemDot) : '';
    final nonce = '${DateTime.now().microsecondsSinceEpoch}';

    final script = _buildStageCommand(base, safeName, stem, ext, nonce);
    final channel = await transport.openCommand(host, credential, script);
    final stderrSub = channel.stderr.listen((_) {}, onError: (Object _) {});
    final out = BytesBuilder(copy: false);
    final stdoutDone = Completer<void>();
    final stdoutSub = channel.stdout.listen(
      (chunk) {
        if (out.length + chunk.length <= 4096) out.add(chunk);
      },
      onError: (Object e) {
        if (!stdoutDone.isCompleted) stdoutDone.completeError(e);
      },
      onDone: () {
        if (!stdoutDone.isCompleted) stdoutDone.complete();
      },
    );

    try {
      for (var offset = 0; offset < bytes.length; offset += _chunkBytes) {
        final end = math.min(offset + _chunkBytes, bytes.length);
        channel.write(Uint8List.sublistView(bytes, offset, end));
        if (end < bytes.length) {
          await Future<void>.delayed(Duration.zero);
        }
      }
      await channel.closeStdin();
      await stdoutDone.future.timeout(_timeout);
      await channel.done.timeout(const Duration(seconds: 10));
      if (channel.exitCode != 0) throw const LinkIssue('fileUpload');

      final remotePath = utf8.decode(out.takeBytes()).trim();
      final prefix = '$base/.agent-chat/uploads/';
      if (!isValidAbsolutePosixPath(remotePath) ||
          !remotePath.startsWith(prefix)) {
        throw const LinkIssue('fileUpload');
      }
      final leaf = remotePath.substring(prefix.length);
      if (leaf.isEmpty || leaf != sanitizeLeafFileName(leaf)) {
        throw const LinkIssue('fileUpload');
      }
      return StagedRemoteFile(
        name: safeName,
        remotePath: remotePath,
        sizeBytes: bytes.length,
        isImage: isImage,
        localCachePath: localCachePath,
      );
    } on LinkIssue {
      rethrow;
    } catch (_) {
      throw const LinkIssue('fileUpload');
    } finally {
      await stdoutSub.cancel();
      await stderrSub.cancel();
      await channel.close();
    }
  }

  /// Lists up to 300 workspace files over the reused SSH connection for `@` mentions.
  Future<List<String>> listWorkspaceFiles({
    required ChatTransport transport,
    required HostProfile host,
    required AuthCredential credential,
    required String cwd,
  }) async {
    if (!isValidAbsolutePosixPath(cwd)) return const [];
    final cmd =
        '/bin/sh -c ${shellQuote('cd ${shellQuote(cwd)} && find . -maxdepth 4 -not -path "*/.git/*" -not -path "*/node_modules/*" -not -path "*/.dart_tool/*" -not -path "*/build/*" -not -path "*/.agent-chat/*" -type f 2>/dev/null | head -n 300')}';
    final channel = await transport.openCommand(host, credential, cmd);
    final stderrSub = channel.stderr.listen((_) {}, onError: (Object _) {});
    final out = BytesBuilder(copy: false);
    try {
      await for (final chunk in channel.stdout.timeout(
        const Duration(seconds: 6),
      )) {
        if (out.length + chunk.length > 64 * 1024) break;
        out.add(chunk);
      }
      final raw = utf8.decode(out.takeBytes(), allowMalformed: true);
      return const LineSplitter()
          .convert(raw)
          .map((l) => l.startsWith('./') ? l.substring(2) : l)
          .where((l) => l.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    } finally {
      await stderrSub.cancel();
      await channel.close();
    }
  }

  String _buildStageCommand(
    String cwd,
    String safeName,
    String stem,
    String ext,
    String nonce,
  ) {
    final inner =
        'set -e; umask 077; '
        'base=${shellQuote(cwd)}; '
        'dir="\$base/.agent-chat/uploads"; '
        'mkdir -p "\$dir"; '
        'if [ ! -f "\$base/.agent-chat/.gitignore" ]; then printf "*\\n" > "\$base/.agent-chat/.gitignore"; fi; '
        'tmp="\$dir/.upload-$nonce.part"; '
        'cat > "\$tmp"; '
        'dest="\$dir/${_escapeDoubleQuoted(safeName)}"; '
        'n=2; '
        'while [ -e "\$dest" ]; do dest="\$dir/${_escapeDoubleQuoted(stem)}-\$n${_escapeDoubleQuoted(ext)}"; n=\$((n+1)); done; '
        'mv "\$tmp" "\$dest"; '
        'printf "%s\\n" "\$dest"';
    return '/bin/sh -c ${shellQuote(inner)}';
  }

  String _escapeDoubleQuoted(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('"', '\\"')
      .replaceAll('\$', '\\\$')
      .replaceAll('`', '\\`');
}
