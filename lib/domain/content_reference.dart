/// A reference is untrusted until interpreted with its originating context.
sealed class ContentReference {
  const ContentReference(this.raw);

  final String raw;

  static final _scheme = RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false);
  static final _lineSuffix = RegExp(r':([1-9]\d*)(?::([1-9]\d*))?$');
  static final _lineFragment = RegExp(r'#L([1-9]\d*)(?:-L([1-9]\d*))?$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  static ContentReference parse(String input) {
    final raw = input.trim();
    if (raw.isEmpty || raw.length > 8192 || _control.hasMatch(raw)) {
      return UnsupportedReference(raw);
    }
    final lower = raw.toLowerCase();
    if (lower.startsWith('http:') || lower.startsWith('https:')) {
      final uri = Uri.tryParse(raw);
      if (uri == null ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          RegExp(r'^[^:]+://[^/?#]*@').hasMatch(raw) ||
          uri.authority.contains('@') ||
          raw.contains(RegExp(r'[\s\\]')) ||
          uri.port < 1 ||
          uri.port > 65535) {
        return UnsupportedReference(raw);
      }
      return WebReference(raw, uri);
    }

    final fragment = _lineFragment.firstMatch(raw);
    var path = fragment == null ? raw : raw.substring(0, fragment.start);
    final suffix = fragment == null ? _lineSuffix.firstMatch(path) : null;
    final line = int.tryParse(fragment?.group(1) ?? suffix?.group(1) ?? '');
    final lastLine = int.tryParse(fragment?.group(2) ?? '');
    final column = int.tryParse(suffix?.group(2) ?? '');
    if (suffix != null) path = path.substring(0, suffix.start);
    if (path.toLowerCase().startsWith('file:')) {
      final uri = Uri.tryParse(path);
      if (uri == null ||
          (uri.authority.isNotEmpty &&
              uri.authority.toLowerCase() != 'localhost') ||
          uri.hasQuery ||
          uri.hasFragment ||
          !uri.path.startsWith('/')) {
        return UnsupportedReference(raw);
      }
      path = uri.path;
    } else if (_scheme.hasMatch(path) || path.startsWith('//')) {
      return UnsupportedReference(raw);
    } else if (!path.contains('/') && !path.contains('.') && line == null) {
      return UnsupportedReference(raw);
    }

    try {
      path = Uri.decodeComponent(path);
    } on FormatException {
      return UnsupportedReference(raw);
    }
    if (path.isEmpty ||
        path.startsWith('//') ||
        path.contains('\\') ||
        _control.hasMatch(path) ||
        (lastLine != null && (line == null || lastLine < line))) {
      return UnsupportedReference(raw);
    }
    return FileReference(
      raw,
      path,
      line: line,
      lastLine: lastLine,
      column: column,
    );
  }
}

final class WebReference extends ContentReference {
  const WebReference(super.raw, this.uri);

  final Uri uri;

  bool get isHostLoopback {
    final host = uri.host.toLowerCase();
    return host == 'localhost' ||
        host == 'localhost.' ||
        host == '::1' ||
        RegExp(r'^127(?:\.\d{1,3}){3}$').hasMatch(host);
  }
}

final class FileReference extends ContentReference {
  const FileReference(
    super.raw,
    this.path, {
    this.line,
    this.lastLine,
    this.column,
  });

  final String path;
  final int? line;
  final int? lastLine;
  final int? column;

  String? resolveAgainst(String? directory) {
    if (path.startsWith('/')) return path;
    if (directory == null || !directory.startsWith('/')) return null;
    return directory.endsWith('/') ? '$directory$path' : '$directory/$path';
  }
}

final class UnsupportedReference extends ContentReference {
  const UnsupportedReference(super.raw);
}
