import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../domain/host_profile.dart';
import '../domain/host_workspace_models.dart';
import '../transport/chat_transport.dart';

/// POSIX single-quote shell escaping (safe against all metacharacters).
String posixShellQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

/// Zero-SFTP remote filesystem operations executed over the pooled SSH
/// transport. All paths are strictly single-quoted and size-capped.
class RemoteFsService {
  static const int defaultTextPreviewCapBytes = 512 * 1024;
  static const int defaultImagePreviewCapBytes = 10 * 1024 * 1024;
  static const Duration commandTimeout = Duration(seconds: 15);

  const RemoteFsService();

  Future<String> _runText(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    final channel = await transport.openCommand(host, credential, command);
    final out = BytesBuilder(copy: false);
    final err = BytesBuilder(copy: false);
    final subOut = channel.stdout.listen(out.add);
    final subErr = channel.stderr.listen(err.add);
    try {
      await channel.done.timeout(commandTimeout);
    } finally {
      await subOut.cancel();
      await subErr.cancel();
      await channel.close();
    }
    return utf8.decode(out.takeBytes(), allowMalformed: true);
  }

  Future<String> resolveHomeDir(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
  ) async {
    final raw = await _runText(transport, host, credential, r'printf "%s" "$HOME"');
    final trimmed = raw.trim();
    return trimmed.isEmpty ? '/' : trimmed;
  }

  /// Lists entries in [dirPath] over SSH without requiring SFTP.
  Future<List<RemoteFileEntry>> listDirectory(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String dirPath, {
    bool showHidden = false,
  }) async {
    final normalized = _normalizePath(dirPath);
    final quoted = posixShellQuote(normalized);
    final showHiddenFlag = showHidden ? '1' : '0';

    // Prefer python3 for structured JSON (handles spaces/unicode cleanly on
    // macOS & Linux); fall back to POSIX sh loop when python3 is unavailable.
    final cmd =
        '''
if command -v python3 >/dev/null 2>&1; then
  python3 -c '
import json, os, sys
root = sys.argv[1]
show_hidden = sys.argv[2] == "1"
out = []
try:
  with os.scandir(root) as it:
    for e in it:
      if not show_hidden and e.name.startswith("."):
        continue
      try:
        st = e.stat(follow_symlinks=True)
        out.append({
          "name": e.name,
          "path": os.path.join(root, e.name),
          "dir": e.is_dir(follow_symlinks=True),
          "size": 0 if e.is_dir(follow_symlinks=True) else int(st.st_size),
          "mtime": int(st.st_mtime * 1000),
        })
      except OSError:
        continue
except OSError:
  pass
print(json.dumps(out))
' $quoted $showHiddenFlag
else
  cd $quoted 2>/dev/null || exit 0
  for f in ${showHidden ? '.* *' : '*'}; do
    [ "\$f" = "." ] || [ "\$f" = ".." ] || [ ! -e "\$f" ] && continue
    if [ -d "\$f" ]; then
      printf "D\\t0\\t%s\\n" "\$f"
    else
      sz=\$(wc -c < "\$f" 2>/dev/null | tr -d " ")
      printf "F\\t%s\\t%s\\n" "\${sz:-0}" "\$f"
    fi
  done
fi
''';

    final output = (await _runText(transport, host, credential, cmd)).trim();
    if (output.isEmpty) return const [];
    final entries = parseDirectoryOutput(output, normalized);
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  /// Pure parser exposed for deterministic unit testing.
  static List<RemoteFileEntry> parseDirectoryOutput(
    String raw,
    String parentDir,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];
    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed) as List;
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(
              (m) => RemoteFileEntry(
                name: m['name'] as String? ?? '',
                path: m['path'] as String? ?? '',
                isDirectory: m['dir'] == true,
                sizeBytes: (m['size'] as num?)?.toInt() ?? 0,
                modifiedAtMs: (m['mtime'] as num?)?.toInt() ?? 0,
              ),
            )
            .where((e) => e.name.isNotEmpty)
            .toList();
      } catch (_) {}
    }

    final base = parentDir == '/' ? '' : parentDir.replaceAll(RegExp(r'/+$'), '');
    final entries = <RemoteFileEntry>[];
    for (final line in trimmed.split('\n')) {
      final parts = line.split('\t');
      if (parts.length < 3) continue;
      final isDir = parts[0] == 'D';
      final size = int.tryParse(parts[1]) ?? 0;
      final name = parts.sublist(2).join('\t');
      if (name.isEmpty || name == '.' || name == '..') continue;
      entries.add(
        RemoteFileEntry(
          name: name,
          path: '$base/$name',
          isDirectory: isDir,
          sizeBytes: size,
        ),
      );
    }
    return entries;
  }

  /// Searches files under [rootPath] matching [query] (case-insensitive
  /// substring on relative path).
  Future<List<RemoteFileEntry>> searchFiles(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String rootPath,
    String query, {
    int limit = 200,
  }) async {
    final normalized = _normalizePath(rootPath);
    final quoted = posixShellQuote(normalized);
    final cmd =
        'cd $quoted 2>/dev/null && ('
        'if command -v rg >/dev/null 2>&1; then rg --files --max-depth 5; '
        "else find . -maxdepth 5 -not -path '*/.git/*' -not -path '*/node_modules/*' -type f | sed 's|^\\./||'; fi"
        ') | head -n 600';
    final raw = await _runText(transport, host, credential, cmd);
    final lowerQuery = query.trim().toLowerCase();
    final base = normalized == '/'
        ? ''
        : normalized.replaceAll(RegExp(r'/+$'), '');
    final out = <RemoteFileEntry>[];
    for (final line in raw.split('\n')) {
      final rel = line.trim();
      if (rel.isEmpty) continue;
      if (lowerQuery.isNotEmpty && !rel.toLowerCase().contains(lowerQuery)) {
        continue;
      }
      final idx = rel.lastIndexOf('/');
      final name = idx >= 0 ? rel.substring(idx + 1) : rel;
      out.add(
        RemoteFileEntry(
          name: name,
          path: '$base/$rel',
          isDirectory: false,
        ),
      );
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Reads a bounded text preview of [entry.path] (default 512 KB cap).
  Future<RemoteFilePreview> readTextPreview(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    RemoteFileEntry entry, {
    int maxBytes = defaultTextPreviewCapBytes,
  }) async {
    final quoted = posixShellQuote(entry.path);
    final sizeRaw = await _runText(
      transport,
      host,
      credential,
      'wc -c < $quoted 2>/dev/null | tr -d " "',
    );
    final totalBytes = int.tryParse(sizeRaw.trim()) ?? entry.sizeBytes;
    final content = await _runText(
      transport,
      host,
      credential,
      'head -c $maxBytes $quoted 2>/dev/null',
    );
    return RemoteFilePreview(
      entry: entry,
      textContent: content,
      truncated: totalBytes > maxBytes,
      totalBytes: totalBytes,
    );
  }

  /// Reads a bounded image preview as bytes via base64 over SSH.
  Future<RemoteFilePreview> readImagePreview(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    RemoteFileEntry entry, {
    int maxBytes = defaultImagePreviewCapBytes,
  }) async {
    final quoted = posixShellQuote(entry.path);
    final sizeRaw = await _runText(
      transport,
      host,
      credential,
      'wc -c < $quoted 2>/dev/null | tr -d " "',
    );
    final totalBytes = int.tryParse(sizeRaw.trim()) ?? entry.sizeBytes;
    if (totalBytes > maxBytes) {
      return RemoteFilePreview(
        entry: entry,
        truncated: true,
        totalBytes: totalBytes,
        errorMessage: 'Image exceeds ${maxBytes ~/ (1024 * 1024)} MB preview limit',
      );
    }
    final b64 = await _runText(
      transport,
      host,
      credential,
      'base64 < $quoted 2>/dev/null | tr -d "\\r\\n"',
    );
    if (b64.trim().isEmpty) {
      return RemoteFilePreview(
        entry: entry,
        totalBytes: totalBytes,
        errorMessage: 'Unable to read image bytes',
      );
    }
    return RemoteFilePreview(
      entry: entry,
      imageBytes: Uint8List.fromList(base64Decode(b64.trim())),
      totalBytes: totalBytes,
    );
  }

  static String _normalizePath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return '/';
    if (trimmed == '/') return '/';
    return trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  static String parentDirectoryOf(String path) {
    final normalized = _normalizePath(path);
    if (normalized == '/' || !normalized.contains('/')) return '/';
    final idx = normalized.lastIndexOf('/');
    if (idx <= 0) return '/';
    return normalized.substring(0, idx);
  }

  static String relativePath(String rootPath, String fullPath) {
    final root = _normalizePath(rootPath);
    if (root == '/') {
      return fullPath.startsWith('/') ? fullPath.substring(1) : fullPath;
    }
    final prefix = '$root/';
    if (fullPath.startsWith(prefix)) {
      return fullPath.substring(prefix.length);
    }
    return fullPath;
  }
}
