import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../transport/catalog_reads.dart';

class ExtensionEntry {
  final String name, description;
  final CatalogKind kind;
  final String? path;
  const ExtensionEntry(this.kind, this.name, this.description, {this.path});
  String get token => '@{${kind.name}:$name}';
  ExtensionEntry scoped(String scope) {
    if (path == null) return this;
    final digest = sha256
        .convert(utf8.encode(jsonEncode([scope, kind.name, name, path])))
        .toString()
        .substring(0, 12);
    return _BoundEntry(kind, name, description, path!, digest);
  }

  bool get selectable => path != null;
}

class _BoundEntry extends ExtensionEntry {
  final String digest;
  const _BoundEntry(
    super.kind,
    super.name,
    super.description,
    String value,
    this.digest,
  ) : super(path: value);
  @override
  String get token => '@{${kind.name}:$name#$digest}';
}

abstract interface class ReferenceValidator {
  Future<void> validateReferences(String text);
}

abstract interface class ExtensionProvider {
  Set<CatalogKind> get catalogs;
  Future<List<ExtensionEntry>> catalog(CatalogKind kind, {bool force = false});
}

List<ExtensionEntry> parseCatalog(CatalogKind kind, Map result, String cwd) {
  final out = <ExtensionEntry>[];
  void add(Map m, {String? path}) {
    final name = m['name'] ?? m['displayName'] ?? m['id'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.contains('}') ||
        name.length > 180 ||
        RegExp(r'[\x00-\x1f]').hasMatch(name)) {
      return;
    }
    final desc = m['description'] ?? m['authStatus'] ?? m['status'] ?? '';
    out.add(
      ExtensionEntry(kind, name, desc.toString().split('\n').first, path: path),
    );
  }

  Iterable<Map> rows(Object? data) =>
      data is List ? data.whereType<Map>() : const [];
  switch (kind) {
    case CatalogKind.skills:
      for (final group in rows(result['data'])) {
        if (group['cwd'] != cwd) continue;
        for (final m in rows(group['skills'])) {
          final path = m['path'];
          add(
            m,
            path: m['enabled'] == true && path is String && path.startsWith('/')
                ? path
                : null,
          );
        }
      }
    case CatalogKind.apps:
      for (final m in rows(result['data'])) {
        final id = m['id'];
        add(
          m,
          path:
              m['isEnabled'] == true &&
                  m['isAccessible'] == true &&
                  id is String &&
                  id.isNotEmpty
              ? 'app://$id'
              : null,
        );
      }
    case CatalogKind.plugins:
      for (final group in rows(result['marketplaces'])) {
        for (final m in rows(group['plugins'])) {
          if (m['installed'] == true) add(m);
        }
      }
    case CatalogKind.mcp:
      for (final m in rows(result['data'])) {
        add(m);
      }
    default:
      break;
  }
  return List.unmodifiable(out);
}

enum SessionAction {
  fast,
  standard,
  compact,
  goal,
  clearGoal,
  restrictWrites,
  defaultAccess,
}

abstract interface class WriteRestriction {
  bool get readOnly;
}

abstract interface class SessionActions {
  Set<SessionAction> get actions;
  Future<void> execute(SessionAction action, {String? objective});
}

abstract interface class NativeReviewer {
  bool get canReview;
}
