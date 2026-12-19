import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TableTint { follow, fill, none }

enum QuickPanelItem {
  inspector,
  git,
  files,
  terminal,
  inventory,
  quotaDashboard,
  remoteSessions,
  settings,
}

enum StepDisplayMode { compact, summary, detailed }

enum StepCollapseTiming { afterTurn, onNextMessage }

enum CollapsedReplyScope { allReplies, finalOnly }

enum TelemetryDetail { compact, detailed }

enum BusySendMode { queue, steer }

enum LinkOpenMode { inAppSheet, externalBrowser }

enum ChatPermissionPreset { readOnly, workspaceEdit, fullAccess }

enum ChatCollabMode { standard, plan, ask }

const Color transparentTableFill = Color(0x00000000);

({Color header, Color? stripe}) tableTintFills(
  TableTint tint, {
  required Color headerColor,
  required Color stripeColor,
}) => switch (tint) {
  TableTint.follow => (header: headerColor, stripe: null),
  TableTint.fill => (header: headerColor, stripe: stripeColor),
  TableTint.none => (header: transparentTableFill, stripe: null),
};

/// Persisted UI, QuickPanel, TableTint, Step Display, and Sending preferences
/// shown in Settings -> Interface and applied live across ChatPage.
class InterfacePrefsController extends ChangeNotifier {
  static const _kTableTint = 'iface.tableTint';
  static const _kQuickSwipe = 'iface.quickPanelSwipe';
  static const _kQuickItems = 'iface.quickPanelItems';
  static const _kCodeWorkView = 'iface.showCodeWorkView';
  static const _kStepDisplay = 'iface.stepDisplayMode';
  static const _kStepCollapse = 'iface.stepCollapseTiming';
  static const _kCollapsedReply = 'iface.collapsedReplyScope';
  static const _kTelemetry = 'iface.telemetryDetail';
  static const _kBusySend = 'iface.busySendMode';
  static const _kLinkOpen = 'iface.linkOpenMode';
  static const _kMaxUploads = 'iface.maxConcurrentUploads';
  static const _kDefaultPerm = 'iface.defaultChatPermission';
  static const _kDefaultMode = 'iface.defaultChatMode';

  static const List<QuickPanelItem> defaultQuickPanelItems = [
    QuickPanelItem.inspector,
    QuickPanelItem.git,
    QuickPanelItem.files,
    QuickPanelItem.terminal,
    QuickPanelItem.settings,
  ];

  TableTint tableTint = TableTint.follow;
  bool quickPanelSwipe = true;
  List<QuickPanelItem> quickPanelItems = List.of(defaultQuickPanelItems);
  bool showCodeWorkView = true;
  StepDisplayMode stepDisplayMode = StepDisplayMode.detailed;
  StepCollapseTiming stepCollapseTiming = StepCollapseTiming.afterTurn;
  CollapsedReplyScope collapsedReplyScope = CollapsedReplyScope.allReplies;
  TelemetryDetail telemetryDetail = TelemetryDetail.detailed;
  BusySendMode busySendMode = BusySendMode.queue;
  LinkOpenMode linkOpenMode = LinkOpenMode.inAppSheet;
  int maxConcurrentUploads = 2;
  bool dismissKeyboardOnSend = false;
  ChatPermissionPreset defaultChatPermission =
      ChatPermissionPreset.workspaceEdit;
  ChatCollabMode defaultChatMode = ChatCollabMode.standard;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      tableTint = _parseEnum(
        TableTint.values,
        prefs.getString(_kTableTint),
        TableTint.follow,
      );
      quickPanelSwipe = prefs.getBool(_kQuickSwipe) ?? true;
      final savedItems = prefs.getStringList(_kQuickItems);
      if (savedItems != null) {
        quickPanelItems = savedItems
            .map((name) => QuickPanelItem.values.asNameMap()[name])
            .whereType<QuickPanelItem>()
            .toList();
      }
      dismissKeyboardOnSend =
          prefs.getBool('iface.dismissKeyboardOnSend') ?? false;
      showCodeWorkView = prefs.getBool(_kCodeWorkView) ?? true;
      stepDisplayMode = _parseEnum(
        StepDisplayMode.values,
        prefs.getString(_kStepDisplay),
        StepDisplayMode.detailed,
      );
      stepCollapseTiming = _parseEnum(
        StepCollapseTiming.values,
        prefs.getString(_kStepCollapse),
        StepCollapseTiming.afterTurn,
      );
      collapsedReplyScope = _parseEnum(
        CollapsedReplyScope.values,
        prefs.getString(_kCollapsedReply),
        CollapsedReplyScope.allReplies,
      );
      telemetryDetail = _parseEnum(
        TelemetryDetail.values,
        prefs.getString(_kTelemetry),
        TelemetryDetail.detailed,
      );
      busySendMode = _parseEnum(
        BusySendMode.values,
        prefs.getString(_kBusySend),
        BusySendMode.queue,
      );
      linkOpenMode = _parseEnum(
        LinkOpenMode.values,
        prefs.getString(_kLinkOpen),
        LinkOpenMode.inAppSheet,
      );
      maxConcurrentUploads = (prefs.getInt(_kMaxUploads) ?? 2).clamp(1, 5);
      defaultChatPermission = _parseEnum(
        ChatPermissionPreset.values,
        prefs.getString(_kDefaultPerm),
        ChatPermissionPreset.workspaceEdit,
      );
      defaultChatMode = _parseEnum(
        ChatCollabMode.values,
        prefs.getString(_kDefaultMode),
        ChatCollabMode.standard,
      );
      notifyListeners();
    } catch (_) {}
  }

  T _parseEnum<T extends Enum>(List<T> values, String? raw, T fallback) =>
      (raw == null ? null : values.asNameMap()[raw]) ?? fallback;

  Future<void> setTableTint(TableTint value) async {
    if (tableTint == value) return;
    tableTint = value;
    notifyListeners();
    await _write((p) => p.setString(_kTableTint, value.name));
  }

  Future<void> setQuickPanelSwipe(bool value) async {
    if (quickPanelSwipe == value) return;
    quickPanelSwipe = value;
    notifyListeners();
    await _write((p) => p.setBool(_kQuickSwipe, value));
  }

  Future<void> setQuickPanelItems(List<QuickPanelItem> items) async {
    quickPanelItems = List.of(items);
    notifyListeners();
    await _write(
      (p) => p.setStringList(
        _kQuickItems,
        quickPanelItems.map((e) => e.name).toList(),
      ),
    );
  }

  Future<void> toggleQuickPanelItem(QuickPanelItem item, bool enabled) async {
    final next = List.of(quickPanelItems);
    if (enabled) {
      if (!next.contains(item)) next.add(item);
    } else {
      next.remove(item);
    }
    await setQuickPanelItems(next);
  }

  Future<void> setShowCodeWorkView(bool value) async {
    if (showCodeWorkView == value) return;
    showCodeWorkView = value;
    notifyListeners();
    await _write((p) => p.setBool(_kCodeWorkView, value));
  }

  Future<void> setStepDisplayMode(StepDisplayMode value) async {
    if (stepDisplayMode == value) return;
    stepDisplayMode = value;
    notifyListeners();
    await _write((p) => p.setString(_kStepDisplay, value.name));
  }

  Future<void> setStepCollapseTiming(StepCollapseTiming value) async {
    if (stepCollapseTiming == value) return;
    stepCollapseTiming = value;
    notifyListeners();
    await _write((p) => p.setString(_kStepCollapse, value.name));
  }

  Future<void> setCollapsedReplyScope(CollapsedReplyScope value) async {
    if (collapsedReplyScope == value) return;
    collapsedReplyScope = value;
    notifyListeners();
    await _write((p) => p.setString(_kCollapsedReply, value.name));
  }

  Future<void> setTelemetryDetail(TelemetryDetail value) async {
    if (telemetryDetail == value) return;
    telemetryDetail = value;
    notifyListeners();
    await _write((p) => p.setString(_kTelemetry, value.name));
  }

  Future<void> setBusySendMode(BusySendMode value) async {
    if (busySendMode == value) return;
    busySendMode = value;
    notifyListeners();
    await _write((p) => p.setString(_kBusySend, value.name));
  }

  Future<void> setLinkOpenMode(LinkOpenMode value) async {
    if (linkOpenMode == value) return;
    linkOpenMode = value;
    notifyListeners();
    await _write((p) => p.setString(_kLinkOpen, value.name));
  }

  Future<void> setDismissKeyboardOnSend(bool value) async {
    if (dismissKeyboardOnSend == value) return;
    dismissKeyboardOnSend = value;
    notifyListeners();
    await _write((p) => p.setBool('iface.dismissKeyboardOnSend', value));
  }

  Future<void> setMaxConcurrentUploads(int value) async {
    final clamped = value.clamp(1, 5);
    if (maxConcurrentUploads == clamped) return;
    maxConcurrentUploads = clamped;
    notifyListeners();
    await _write((p) => p.setInt(_kMaxUploads, clamped));
  }

  Future<void> setDefaultChatPermission(ChatPermissionPreset value) async {
    if (defaultChatPermission == value) return;
    defaultChatPermission = value;
    notifyListeners();
    await _write((p) => p.setString(_kDefaultPerm, value.name));
  }

  Future<void> setDefaultChatMode(ChatCollabMode value) async {
    if (defaultChatMode == value) return;
    defaultChatMode = value;
    notifyListeners();
    await _write((p) => p.setString(_kDefaultMode, value.name));
  }

  Future<void> resetDefaults() async {
    tableTint = TableTint.follow;
    quickPanelSwipe = true;
    quickPanelItems = List.of(defaultQuickPanelItems);
    showCodeWorkView = true;
    stepDisplayMode = StepDisplayMode.detailed;
    stepCollapseTiming = StepCollapseTiming.afterTurn;
    collapsedReplyScope = CollapsedReplyScope.allReplies;
    telemetryDetail = TelemetryDetail.detailed;
    busySendMode = BusySendMode.queue;
    linkOpenMode = LinkOpenMode.inAppSheet;
    maxConcurrentUploads = 2;
    dismissKeyboardOnSend = false;
    defaultChatPermission = ChatPermissionPreset.workspaceEdit;
    defaultChatMode = ChatCollabMode.standard;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in const [
        _kTableTint,
        _kQuickSwipe,
        _kQuickItems,
        _kCodeWorkView,
        _kStepDisplay,
        _kStepCollapse,
        _kCollapsedReply,
        _kTelemetry,
        _kBusySend,
        _kLinkOpen,
        _kMaxUploads,
        'iface.dismissKeyboardOnSend',
        _kDefaultPerm,
        _kDefaultMode,
      ]) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }

  Future<void> _write(Future<bool> Function(SharedPreferences p) op) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await op(prefs);
    } catch (_) {}
  }
}
