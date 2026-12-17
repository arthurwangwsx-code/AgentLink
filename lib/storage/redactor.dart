/// Redacts secrets, credentials, bearer tokens, private key blocks, and local
/// home directory usernames before local export or diagnostic sharing.
abstract final class SecretRedactor {
  static final _privateKeyBlock = RegExp(
    r'-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----',
    multiLine: true,
  );
  static final _bearerToken = RegExp(
    r'(Bearer\s+)[A-Za-z0-9._~+/-]{12,}=*',
    caseSensitive: false,
  );
  static final _apiKeyPrefixes = RegExp(
    r'\b(sk-[A-Za-z0-9_-]{12,}|ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[baprs]-[A-Za-z0-9-]{12,}|AIza[0-9A-Za-z_-]{20,})\b',
  );
  static final _urlCredentials = RegExp(
    r'(https?|ssh|ftp|postgres|postgresql|mysql|redis|mongodb)://([^/\s:@]+):([^/\s@]+)@',
    caseSensitive: false,
  );
  static final _keyValueSecret = RegExp(
    r'''\b(password|passwd|secret|api[_-]?key|access[_-]?token|refresh[_-]?token)\s*([:=])\s*(['"]?)[^\s'",;]{4,}\3''',
    caseSensitive: false,
  );
  static final _homePathMac = RegExp(r'/Users/[A-Za-z0-9._-]+/');
  static final _quotedKeyValueSecret = RegExp(
    r'''((?:"|')?\b(?:password|passwd|secret|api[_-]?key|access[_-]?token|refresh[_-]?token)(?:"|')?\s*[:=]\s*)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')''',
    caseSensitive: false,
  );
  static final _homePathLinux = RegExp(r'/home/[A-Za-z0-9._-]+/');

  static String redact(String input) {
    if (input.isEmpty) return input;
    var out = input;
    out = out.replaceAll(_privateKeyBlock, '[REDACTED PRIVATE KEY]');
    out = out.replaceAllMapped(
      _urlCredentials,
      (m) => '${m.group(1)}://${m.group(2)}:[REDACTED]@',
    );
    out = out.replaceAllMapped(_bearerToken, (m) => '${m.group(1)}[REDACTED]');
    out = out.replaceAll(_apiKeyPrefixes, '[REDACTED_KEY]');
    out = out.replaceAllMapped(
      _quotedKeyValueSecret,
      (m) => '${m.group(1)}"[REDACTED]"',
    );
    out = out.replaceAllMapped(
      _keyValueSecret,
      (m) => '${m.group(1)}${m.group(2)}[REDACTED]',
    );
    out = out.replaceAll(_homePathMac, '~/');
    out = out.replaceAll(_homePathLinux, '~/');
    return out;
  }
}
