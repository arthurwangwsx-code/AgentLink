import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/host_profile.dart';
import '../domain/host_workspace_models.dart';
import '../remote/remote_fs_service.dart';
import '../storage/preferences_store.dart';
import 'connection_controller.dart';

class WorkspaceController extends ChangeNotifier {
  final ConnectionController connection;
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
    final list = workspacesForHost(hostKey);
    return list.isEmpty ? null : list.first;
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
    _activeIdByHost[hostKey] = record.id;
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
    if (_activeIdByHost[removed.hostKey] == workspaceId) {
      _activeIdByHost.remove(removed.hostKey);
    }
    await _persist();
    notifyListeners();
  }

  Future<String> resolveHomeDir() async {
    final host = connection.verifiedHost;
    if (host == null) return '/';
    final transport = connection.transports.resolve(host.transport);
    return fs.resolveHomeDir(
      transport,
      host,
      AuthCredential.password(connection.currentPassword),
    );
  }

  Future<List<RemoteFileEntry>> listDirectory(
    String dirPath, {
    bool showHidden = false,
  }) async {
    final host = connection.verifiedHost;
    if (host == null) return const [];
    final transport = connection.transports.resolve(host.transport);
    return fs.listDirectory(
      transport,
      host,
      AuthCredential.password(connection.currentPassword),
      dirPath,
      showHidden: showHidden,
    );
  }

  Future<List<RemoteFileEntry>> searchFiles(
    String rootPath,
    String query,
  ) async {
    final host = connection.verifiedHost;
    if (host == null) return const [];
    final transport = connection.transports.resolve(host.transport);
    return fs.searchFiles(
      transport,
      host,
      AuthCredential.password(connection.currentPassword),
      rootPath,
      query,
    );
  }

  Future<RemoteFilePreview> loadPreview(RemoteFileEntry entry) async {
    final host = connection.verifiedHost;
    if (host == null) {
      return RemoteFilePreview(entry: entry, errorMessage: 'No active host');
    }
    final transport = connection.transports.resolve(host.transport);
    final cred = AuthCredential.password(connection.currentPassword);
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
