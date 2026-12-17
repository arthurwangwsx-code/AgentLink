import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../domain/agent_profile.dart';
import '../domain/host_profile.dart';
import '../transport/chat_transport.dart';

class RemoteDesktopSession {
  final String sessionId;
  final BackendProtocol protocol;
  final String title;
  final String cwd;
  final int updatedAtMs;
  final String sourceLabel; // e.g. 'Codex', 'Claude Code'

  const RemoteDesktopSession({
    required this.sessionId,
    required this.protocol,
    required this.title,
    required this.cwd,
    required this.updatedAtMs,
    required this.sourceLabel,
  });
}

/// Scans existing desktop Agent sessions (`~/.codex/sessions`,
/// `~/.claude/projects`) over the reused SSH connection so users can take over
/// a Mac/Linux desktop chat directly on mobile.
class RemoteSessionScanner {
  const RemoteSessionScanner();

  Future<List<RemoteDesktopSession>> scan(
    ChatTransport transport,
    HostProfile host,
    AuthCredential credential, {
    int limit = 40,
  }) async {
    final cmd = '''
python3 -c '
import glob, json, os
out = []
home = os.path.expanduser("~")

# 1. Codex JSONL sessions under ~/.codex/sessions
for path in sorted(glob.glob(os.path.join(home, ".codex", "sessions", "**", "*.jsonl"), recursive=True), key=os.path.getmtime, reverse=True)[:$limit]:
  try:
    sid = os.path.splitext(os.path.basename(path))[0]
    cwd = home
    title = sid
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
      for i, line in enumerate(f):
        if i > 40: break
        obj = json.loads(line)
        if obj.get("type") == "session_meta":
          p = obj.get("payload") or {}
          sid = p.get("id") or sid
          cwd = p.get("cwd") or cwd
        elif obj.get("type") == "response_item":
          p = obj.get("payload") or {}
          if p.get("role") == "user":
            content = p.get("content")
            if isinstance(content, list):
              for part in content:
                if isinstance(part, dict) and part.get("text"):
                  title = str(part["text"]).strip().splitlines()[0][:80]
                  break
            break
    out.append({"id": sid, "proto": "codex_jsonl", "title": title, "cwd": cwd, "ts": int(os.path.getmtime(path)*1000), "src": "Codex"})
  except Exception:
    pass

# 2. Claude Code sessions under ~/.claude/projects
for path in sorted(glob.glob(os.path.join(home, ".claude", "projects", "*", "*.jsonl")), key=os.path.getmtime, reverse=True)[:$limit]:
  try:
    sid = os.path.splitext(os.path.basename(path))[0]
    cwd = home
    title = sid
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
      for i, line in enumerate(f):
        if i > 30: break
        obj = json.loads(line)
        if obj.get("cwd"): cwd = obj["cwd"]
        if obj.get("type") == "user":
          msg = obj.get("message") or {}
          c = msg.get("content")
          if isinstance(c, str) and c.strip():
            title = c.strip().splitlines()[0][:80]
            break
    out.append({"id": sid, "proto": "claude_stream_json", "title": title, "cwd": cwd, "ts": int(os.path.getmtime(path)*1000), "src": "Claude Code"})
  except Exception:
    pass

out.sort(key=lambda x: x["ts"], reverse=True)
print(json.dumps(out[:$limit]))
' 2>/dev/null
''';

    final ch = await transport.openCommand(host, credential, cmd);
    final buf = BytesBuilder(copy: false);
    final sub = ch.stdout.listen(buf.add);
    try {
      await ch.done.timeout(const Duration(seconds: 15));
    } finally {
      await sub.cancel();
      await ch.close();
    }
    return parseScannerOutput(utf8.decode(buf.takeBytes(), allowMalformed: true));
  }

  static List<RemoteDesktopSession> parseScannerOutput(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('[')) return const [];
    try {
      final decoded = jsonDecode(trimmed) as List;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(
            (m) => RemoteDesktopSession(
              sessionId: m['id']?.toString() ?? '',
              protocol: BackendProtocol.parse(m['proto']?.toString()),
              title: m['title']?.toString() ?? 'Session',
              cwd: m['cwd']?.toString() ?? '/',
              updatedAtMs: (m['ts'] as num?)?.toInt() ?? 0,
              sourceLabel: m['src']?.toString() ?? 'Agent',
            ),
          )
          .where((s) => s.sessionId.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
