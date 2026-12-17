import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';
import 'remote_fs_service.dart';

class GitFileStatus {
  final String path;
  final String statusCode; // e.g. 'M', 'A', 'D', '??'

  const GitFileStatus({required this.path, required this.statusCode});

  bool get isUntracked => statusCode == '??';
}

class GitWorkspaceStatus {
  final bool isGitRepo;
  final String branch;
  final String? remoteUrl;
  final List<GitFileStatus> files;

  const GitWorkspaceStatus({
    required this.isGitRepo,
    this.branch = '',
    this.remoteUrl,
    this.files = const [],
  });
}

/// Zero-SFTP remote git operations executed over the pooled SSH transport.
class RemoteGitService {
  const RemoteGitService();

  Future<String> _run(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String command,
  ) async {
    final ch = await transport.openCommand(host, credential, command);
    final out = BytesBuilder(copy: false);
    final sub = ch.stdout.listen(out.add);
    try {
      await ch.done.timeout(const Duration(seconds: 15));
    } finally {
      await sub.cancel();
      await ch.close();
    }
    return utf8.decode(out.takeBytes(), allowMalformed: true);
  }

  Future<GitWorkspaceStatus> readStatus(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String cwd,
  ) async {
    final q = posixShellQuote(cwd);
    final raw = await _run(
      transport,
      host,
      credential,
      'cd $q 2>/dev/null && git rev-parse --is-inside-work-tree >/dev/null 2>&1 && ('
      'git status --porcelain=v1 -b; '
      'printf "__REMOTE__%s\\n" "\$(git remote get-url origin 2>/dev/null || true)"'
      ') || printf "__NOT_GIT__\\n"',
    );
    return parseGitStatusOutput(raw);
  }

  Future<List<String>> listBranches(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String cwd,
  ) async {
    final q = posixShellQuote(cwd);
    final raw = await _run(
      transport,
      host,
      credential,
      'cd $q 2>/dev/null && git branch --format="%(refname:short)" 2>/dev/null',
    );
    return raw
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
  }

  Future<String> readFileDiff(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String cwd,
    String filePath,
  ) async {
    final qCwd = posixShellQuote(cwd);
    final qFile = posixShellQuote(filePath);
    return _run(
      transport,
      host,
      credential,
      'cd $qCwd 2>/dev/null && git diff HEAD -- $qFile 2>/dev/null | head -c 65536',
    );
  }

  Future<bool> checkoutBranch(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential,
    String cwd,
    String branch,
  ) async {
    final qCwd = posixShellQuote(cwd);
    final qBranch = posixShellQuote(branch);
    final ch = await transport.openCommand(
      host,
      credential,
      'cd $qCwd && git checkout $qBranch',
    );
    try {
      await ch.done.timeout(const Duration(seconds: 15));
      return ch.exitCode == null || ch.exitCode == 0;
    } finally {
      await ch.close();
    }
  }

  static GitWorkspaceStatus parseGitStatusOutput(String raw) {
    if (raw.contains('__NOT_GIT__') || raw.trim().isEmpty) {
      return const GitWorkspaceStatus(isGitRepo: false);
    }
    var branch = '';
    String? remoteUrl;
    final files = <GitFileStatus>[];
    for (final line in raw.split('\n')) {
      if (line.startsWith('__REMOTE__')) {
        final u = line.substring('__REMOTE__'.length).trim();
        if (u.isNotEmpty) remoteUrl = u;
        continue;
      }
      if (line.startsWith('## ')) {
        final head = line.substring(3).trim();
        branch = head.split('...').first.trim();
        continue;
      }
      if (line.length >= 4) {
        final code = line.substring(0, 2).trim();
        final path = line.substring(3).trim();
        if (path.isNotEmpty) {
          files.add(
            GitFileStatus(path: path, statusCode: code.isEmpty ? 'M' : code),
          );
        }
      }
    }
    return GitWorkspaceStatus(
      isGitRepo: true,
      branch: branch,
      remoteUrl: remoteUrl,
      files: files,
    );
  }

  /// Extracts `(owner, repo)` from SSH or HTTPS GitHub remote URLs.
  static ({String owner, String repo})? parseGitHubSlug(String? remoteUrl) {
    if (remoteUrl == null || remoteUrl.trim().isEmpty) return null;
    final m = RegExp(
      r'github\.com[:/]([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+?)(?:\.git)?$',
    ).firstMatch(remoteUrl.trim());
    if (m == null) return null;
    return (owner: m.group(1)!, repo: m.group(2)!);
  }
}
