import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../domain/agent_profile.dart';

import 'package:flutter/foundation.dart';

import '../domain/host_workspace_models.dart';
import '../remote/remote_fs_service.dart';
import '../storage/preferences_store.dart';
import 'connection_controller.dart';

class WorkspaceController extends ChangeNotifier {
  final ConnectionController connection;
  ValueChanged<String>? onRemoved;
  final PreferencesStore prefs;
  final RemoteFsService fs;

  final List<WorkspaceRecord> _workspaces = [];
  final Map<String, String> _activeIdByHost = {};
  bool _loaded = false;

  WorkspaceController({
    required this.connection,
    PreferencesStore? prefs,
    this.fs = const RemoteFsService(),
  }) : prefs = prefs ?? connection.prefs;

  List<WorkspaceRecord> get all => List.unmodifiable(_workspaces);
  WorkspaceRecord? find(String? key, String? id) =>
      _workspaces.where((w) => w.hostKey == key && w.id == id).firstOrNull;
  Future<void> clearSelection(String key) async {
    _activeIdByHost.remove(key);
    await _persist();
    notifyListeners();
  }

  String _key(String host, AgentProfile a) =>
      'agent:${sha256.convert(utf8.encode(jsonEncode([host, a.configId, a.protocol.name, a.executable, a.args])))}';
  WorkspaceRecord? remembered(String host, AgentProfile agent) =>
      find(host, _activeIdByHost[_key(host, agent)]);
  Future<void> remember(
    String host,
    AgentProfile agent,
    WorkspaceRecord? record,
  ) async {
    _activeIdByHost[_key(host, agent)] = record?.id ?? '';
    if (record == null) {
      await clearSelection(host);
    } else {
      await selectWorkspace(host, record.id);
    }
  }

  bool get loaded => _loaded;

  List<WorkspaceRecord> workspacesForHost(String hostKey) {
    final list = _workspaces.where((w) => w.hostKey == hostKey).toList();
    list.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.lastUsedAtMs.compareTo(a.lastUsedAtMs);
    });
    return list;
  }

  WorkspaceRecord? activeWorkspaceForHost(String hostKey) {
    final activeId = _activeIdByHost[hostKey];
    if (activeId != null) {
      for (final w in _workspaces) {
        if (w.id == activeId && w.hostKey == hostKey) return w;
      }
    }
    return null;
  }

  WorkspaceRecord? get activeWorkspace {
    final host = connection.verifiedHost;
    if (host == null) return null;
    return activeWorkspaceForHost(host.hostKey);
  }

  String? get activeRemoteCwd =>
      activeWorkspace?.remotePath ?? connection.selectedAgent?.cwd;

  Future<void> load() async {
    try {
      final loaded = await prefs.loadWorkspaces();
      final activeMap = await prefs.loadActiveWorkspaces();
      _workspaces
        ..clear()
        ..addAll(loaded);
      _activeIdByHost
        ..clear()
        ..addAll(activeMap);
      _loaded = true;
      notifyListeners();
    } catch (_) {
      _loaded = true;
    }
  }

  Future<WorkspaceRecord> addOrSelectWorkspace({
    required String hostKey,
    required String remotePath,
    String displayName = '',
    bool activate = true,
  }) async {
    final normalized = remotePath.trim().isEmpty
        ? '/'
        : remotePath.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanPath = normalized.isEmpty ? '/' : normalized;
    final now = DateTime.now().millisecondsSinceEpoch;
    final existingIdx = _workspaces.indexWhere(
      (w) => w.hostKey == hostKey && w.remotePath == cleanPath,
    );
    late final WorkspaceRecord record;
    if (existingIdx >= 0) {
      final current = _workspaces[existingIdx];
      record = current.copyWith(
        displayName: displayName.isNotEmpty ? displayName : current.displayName,
        lastUsedAtMs: now,
      );
      _workspaces[existingIdx] = record;
    } else {
      record = WorkspaceRecord(
        id: 'ws_${now}_${_workspaces.length}',
        hostKey: hostKey,
        remotePath: cleanPath,
        displayName: displayName.trim(),
        lastUsedAtMs: now,
      );
      _workspaces.add(record);
    }
    if (activate) _activeIdByHost[hostKey] = record.id;
    await _persist();
    notifyListeners();
    return record;
  }

  Future<void> selectWorkspace(String hostKey, String workspaceId) async {
    final idx = _workspaces.indexWhere(
      (w) => w.id == workspaceId && w.hostKey == hostKey,
    );
    if (idx < 0) return;
    _workspaces[idx] = _workspaces[idx].copyWith(
      lastUsedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _activeIdByHost[hostKey] = workspaceId;
    await _persist();
    notifyListeners();
  }

  Future<void> renameWorkspace(String workspaceId, String displayName) async {
    final idx = _workspaces.indexWhere((w) => w.id == workspaceId);
    if (idx < 0) return;
    _workspaces[idx] = _workspaces[idx].copyWith(
      displayName: displayName.trim(),
    );
    await _persist();
    notifyListeners();
  }

  Future<void> togglePin(String workspaceId) async {
    final idx = _workspaces.indexWhere((w) => w.id == workspaceId);
    if (idx < 0) return;
    final current = _workspaces[idx];
    _workspaces[idx] = current.copyWith(isPinned: !current.isPinned);
    await _persist();
    notifyListeners();
  }

  Future<void> removeWorkspace(String workspaceId) async {
    final idx = _workspaces.indexWhere((w) => w.id == workspaceId);
    if (idx < 0) return;
    final removed = _workspaces.removeAt(idx);
    onRemoved?.call(workspaceId);
    _activeIdByHost.removeWhere((_, value) => value == workspaceId);
    if (_activeIdByHost[removed.hostKey] == workspaceId) {
      _activeIdByHost.remove(removed.hostKey);
    }
    await _persist();
    notifyListeners();
  }

  Future<String> resolveHomeDir({String? hostKey}) async {
    final host = hostKey == null
        ? connection.verifiedHost
        : connection.resolveHost(hostKey);
    if (host == null) return '/';
    final transport = connection.transports.resolve(host.transport);
    return fs.resolveHomeDir(
      transport,
      host,
      await connection.credentialForHost(host),
    );
  }

  Stream<List<RemoteFileEntry>> directoryPages(
    String hostKey,
    String pool,
    String path, {
    required bool showHidden,
    required String query,
  }) async* {
    final host = connection.resolveHost(hostKey);
    if (host == null ||
        host.poolKey != pool ||
        host.fingerprint.isEmpty ||
        connection.isDemoMode) {
      throw StateError('Host unavailable');
    }
    final auth = await connection.credentialForHost(host);
    if (connection.resolveHost(hostKey)?.poolKey != pool) return;
    yield* fs.pages(
      connection.transports.resolve(host.transport),
      host,
      auth,
      path,
      showHidden: showHidden,
      query: query,
    );
  }

  Future<List<RemoteFileEntry>> listDirectory(
    String dirPath, {
    bool showHidden = false,
    String? hostKey,
  }) async {
    final host = hostKey == null
        ? connection.verifiedHost
        : connection.resolveHost(hostKey);
    if (host == null) {
      if (hostKey != null) throw StateError('Host is no longer available');
      return const [];
    }
    final transport = connection.transports.resolve(host.transport);
    return fs.listDirectory(
      transport,
      host,
      await connection.credentialForHost(host),
      dirPath,
      showHidden: showHidden,
    );
  }

  Future<List<RemoteFileEntry>> searchFiles(
    String rootPath,
    String query, {
    String? hostKey,
  }) async {
    final host = hostKey == null
        ? connection.verifiedHost
        : connection.resolveHost(hostKey);
    if (host == null) {
      if (hostKey != null) throw StateError('Host is no longer available');
      return const [];
    }
    final transport = connection.transports.resolve(host.transport);
    return fs.searchFiles(
      transport,
      host,
      await connection.credentialForHost(host),
      rootPath,
      query,
    );
  }

  Future<RemoteFilePreview> loadPreview(
    RemoteFileEntry entry, {
    String? hostKey,
  }) async {
    final host = hostKey == null
        ? connection.verifiedHost
        : connection.resolveHost(hostKey);
    if (host == null) {
      return RemoteFilePreview(entry: entry, errorMessage: 'No active host');
    }
    final transport = connection.transports.resolve(host.transport);
    final cred = await connection.credentialForHost(host);
    if (entry.isImage) {
      return fs.readImagePreview(transport, host, cred, entry);
    }
    return fs.readTextPreview(transport, host, cred, entry);
  }

  Future<void> _persist() async {
    try {
      await prefs.saveWorkspaces(_workspaces);
      await prefs.saveActiveWorkspaces(_activeIdByHost);
    } catch (_) {}
  }
}
