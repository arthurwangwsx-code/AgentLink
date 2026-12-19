import 'package:adaptive_ui/surfaces.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../feel/feel_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/interface_prefs_controller.dart';

/// Interface settings (`设置 -> 界面`) covering Sound & Haptics, Swipe-left
/// Quick Panel, Markdown Table Tint previews, Chat/Step Display controls, and
/// Sending/Upload behavior.
class InterfaceSettingsPage extends StatelessWidget {
  final InterfacePrefsController prefs;
  final FeelService feel;

  const InterfaceSettingsPage({
    super.key,
    required this.prefs,
    required this.feel,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(l10n.interfaceSettingsTitle),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(6),
          child: Material(
            color: dark
                ? Colors.white.withValues(alpha: 0.07)
                : colors.surfaceContainerHigh,
            shape: CircleBorder(
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.35),
                width: 0.6,
              ),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).maybePop(),
              child: const Icon(Icons.arrow_back_rounded, size: 20),
            ),
          ),
        ),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([prefs, feel]),
        builder: (context, _) {
          final fp = feel.prefs;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              // 1. Sound & Haptics
              _GlassSection(
                title: l10n.feelSectionTitle,
                children: [
                  SwitchListTile.adaptive(
                    key: const Key('feel_haptics'),
                    title: Text(l10n.feelHapticsTitle),
                    subtitle: Text(l10n.feelHapticsDesc),
                    value: fp.haptics,
                    onChanged: (v) {
                      unawaited(feel.updatePrefs(fp.copyWith(haptics: v)));
                      if (v) feel.moment(HapticKind.on);
                    },
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('feel_stream_haptics'),
                    title: Text(l10n.feelStreamHapticsTitle),
                    subtitle: Text(l10n.feelStreamHapticsDesc),
                    value: fp.haptics && fp.streamHaptics && feel.fineMotor,
                    onChanged: fp.haptics && feel.fineMotor
                        ? (v) {
                            feel.toggle(v);
                            unawaited(
                              feel.updatePrefs(fp.copyWith(streamHaptics: v)),
                            );
                          }
                        : null,
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('feel_sounds'),
                    title: Text(l10n.feelSoundsTitle),
                    subtitle: Text(l10n.feelSoundsDesc),
                    value: fp.sounds,
                    onChanged: (v) {
                      unawaited(feel.updatePrefs(fp.copyWith(sounds: v)));
                      if (v) feel.moment(HapticKind.on, SoundCue.switchOn);
                    },
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('feel_launch_sound'),
                    title: Text(l10n.feelLaunchSoundTitle),
                    subtitle: Text(l10n.feelLaunchSoundDesc),
                    value: fp.sounds && fp.launchSound,
                    onChanged: fp.sounds
                        ? (v) {
                            feel.toggle(v);
                            unawaited(
                              feel.updatePrefs(fp.copyWith(launchSound: v)),
                            );
                          }
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 2. Swipe-left Quick Entry
              _GlassSection(
                title: l10n.quickPanelSectionTitle,
                children: [
                  SwitchListTile.adaptive(
                    key: const Key('iface_quick_swipe'),
                    title: Text(l10n.quickPanelSwipeTitle),
                    subtitle: Text(l10n.quickPanelSwipeDesc),
                    value: prefs.quickPanelSwipe,
                    onChanged: (v) {
                      feel.toggle(v);
                      unawaited(prefs.setQuickPanelSwipe(v));
                    },
                  ),
                  ListTile(
                    key: const Key('iface_quick_items'),
                    title: Text(l10n.quickPanelVisibleItemsTitle),
                    subtitle: Text(
                      prefs.quickPanelItems.isEmpty
                          ? l10n.quickPanelEmptyHint
                          : prefs.quickPanelItems
                                .map((e) => quickPanelItemLabel(l10n, e))
                                .join('、'),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _openQuickItemsSheet(context),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 3. Markdown Table Tint
              _GlassSection(
                title: l10n.tableTintSectionTitle,
                children: [
                  for (final tint in TableTint.values)
                    ListTile(
                      key: Key('tableTint_${tint.name}'),
                      title: Text(switch (tint) {
                        TableTint.follow => l10n.tableTintFollowTitle,
                        TableTint.fill => l10n.tableTintFillTitle,
                        TableTint.none => l10n.tableTintNoneTitle,
                      }),
                      subtitle: Text(switch (tint) {
                        TableTint.follow => l10n.tableTintFollowDesc,
                        TableTint.fill => l10n.tableTintFillDesc,
                        TableTint.none => l10n.tableTintNoneDesc,
                      }),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _TableTintPreview(
                            tint: tint,
                            selected: prefs.tableTint == tint,
                          ),
                          const SizedBox(width: 10),
                          Icon(
                            prefs.tableTint == tint
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: prefs.tableTint == tint
                                ? colors.primary
                                : colors.outline,
                          ),
                        ],
                      ),
                      onTap: () {
                        feel.moment(HapticKind.tick);
                        unawaited(prefs.setTableTint(tint));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 18),

              // 4. Chat & Work View Display
              _GlassSection(
                title: l10n.chatDisplaySectionTitle,
                children: [
                  SwitchListTile.adaptive(
                    key: const Key('iface_code_work_view'),
                    title: Text(l10n.showCodeWorkViewTitle),
                    value: prefs.showCodeWorkView,
                    onChanged: (v) {
                      feel.toggle(v);
                      unawaited(prefs.setShowCodeWorkView(v));
                    },
                  ),
                  ListTile(
                    key: const Key('iface_step_display_mode'),
                    title: Text(l10n.stepDisplayModeTitle),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _stepModeLabel(l10n, prefs.stepDisplayMode),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, size: 18),
                      ],
                    ),
                    onTap: () => _pickStepDisplayMode(context),
                  ),
                  _PillSegmentRow<StepCollapseTiming>(
                    title: l10n.stepCollapseTimingTitle,
                    selected: prefs.stepCollapseTiming,
                    segments: [
                      (
                        StepCollapseTiming.afterTurn,
                        l10n.stepCollapseAfterTurn,
                      ),
                      (
                        StepCollapseTiming.onNextMessage,
                        l10n.stepCollapseOnNextMsg,
                      ),
                    ],
                    onChanged: (v) {
                      feel.moment(HapticKind.tick);
                      unawaited(prefs.setStepCollapseTiming(v));
                    },
                  ),
                  _PillSegmentRow<CollapsedReplyScope>(
                    title: l10n.collapsedReplyScopeTitle,
                    selected: prefs.collapsedReplyScope,
                    segments: [
                      (CollapsedReplyScope.allReplies, l10n.collapsedReplyAll),
                      (
                        CollapsedReplyScope.finalOnly,
                        l10n.collapsedReplyFinalOnly,
                      ),
                    ],
                    onChanged: (v) {
                      feel.moment(HapticKind.tick);
                      unawaited(prefs.setCollapsedReplyScope(v));
                    },
                  ),
                  _PillSegmentRow<TelemetryDetail>(
                    title: l10n.telemetryDetailTitle,
                    selected: prefs.telemetryDetail,
                    segments: [
                      (TelemetryDetail.compact, l10n.telemetryCompact),
                      (TelemetryDetail.detailed, l10n.telemetryDetailed),
                    ],
                    onChanged: (v) {
                      feel.moment(HapticKind.tick);
                      unawaited(prefs.setTelemetryDetail(v));
                    },
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 5. Sending & Interaction
              _GlassSection(
                title: l10n.chatSendingSectionTitle,
                children: [
                  SwitchListTile(
                    title: Text(l10n.dismissKeyboardOnSend),
                    value: prefs.dismissKeyboardOnSend,
                    onChanged: prefs.setDismissKeyboardOnSend,
                  ),
                  _InlineSegmentTile<BusySendMode>(
                    title: l10n.busySendModeTitle,
                    subtitle: l10n.busySendModeDesc,
                    selected: prefs.busySendMode,
                    segments: [
                      (BusySendMode.queue, l10n.busySendQueue),
                      (BusySendMode.steer, l10n.busySendSteer),
                    ],
                    onChanged: (v) {
                      feel.moment(HapticKind.tick);
                      unawaited(prefs.setBusySendMode(v));
                    },
                  ),
                  _InlineSegmentTile<LinkOpenMode>(
                    title: l10n.linkOpenModeTitle,
                    selected: prefs.linkOpenMode,
                    segments: [
                      (LinkOpenMode.inAppSheet, l10n.linkOpenInApp),
                      (LinkOpenMode.externalBrowser, l10n.linkOpenExternal),
                    ],
                    onChanged: (v) {
                      feel.moment(HapticKind.tick);
                      unawaited(prefs.setLinkOpenMode(v));
                    },
                  ),
                  ListTile(
                    key: const Key('iface_max_uploads'),
                    title: Text(l10n.maxConcurrentUploadsTitle),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.concurrentUploadsValue(
                            prefs.maxConcurrentUploads,
                          ),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, size: 18),
                      ],
                    ),
                    onTap: () => _pickConcurrentUploads(context),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  String _stepModeLabel(AppLocalizations l10n, StepDisplayMode m) =>
      switch (m) {
        StepDisplayMode.compact => l10n.stepModeCompact,
        StepDisplayMode.summary => l10n.stepModeSummary,
        StepDisplayMode.detailed => l10n.stepModeDetailed,
      };

  Future<void> _pickStepDisplayMode(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    await adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in StepDisplayMode.values)
              ListTile(
                title: Text(_stepModeLabel(l10n, mode)),
                trailing: prefs.stepDisplayMode == mode
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  feel.moment(HapticKind.tick);
                  unawaited(prefs.setStepDisplayMode(mode));
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickConcurrentUploads(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    await adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final n in const [1, 2, 3, 4, 5])
              ListTile(
                title: Text(l10n.concurrentUploadsValue(n)),
                trailing: prefs.maxConcurrentUploads == n
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () {
                  feel.moment(HapticKind.tick);
                  unawaited(prefs.setMaxConcurrentUploads(n));
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickItemsSheet(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    await adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: prefs,
        builder: (context, _) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    l10n.quickPanelVisibleItemsTitle,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              for (final item in QuickPanelItem.values)
                CheckboxListTile(
                  value: prefs.quickPanelItems.contains(item),
                  title: Text(quickPanelItemLabel(l10n, item)),
                  secondary: Icon(quickPanelItemIcon(item), size: 20),
                  onChanged: (v) {
                    feel.toggle(v ?? false);
                    unawaited(prefs.toggleQuickPanelItem(item, v ?? false));
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String quickPanelItemLabel(AppLocalizations l10n, QuickPanelItem item) =>
    switch (item) {
      QuickPanelItem.inspector => l10n.quickItemInspector,
      QuickPanelItem.git => l10n.quickItemGit,
      QuickPanelItem.files => l10n.quickItemFiles,
      QuickPanelItem.terminal => l10n.quickItemTerminal,
      QuickPanelItem.inventory => l10n.quickItemInventory,
      QuickPanelItem.remoteSessions => l10n.quickItemRemoteSessions,
      QuickPanelItem.settings => l10n.quickItemSettings,
      QuickPanelItem.quotaDashboard => l10n.quotaDashboardTitle,
    };

IconData quickPanelItemIcon(QuickPanelItem item) => switch (item) {
  QuickPanelItem.inspector => Icons.analytics_outlined,
  QuickPanelItem.git => Icons.call_split_rounded,
  QuickPanelItem.files => Icons.folder_open_outlined,
  QuickPanelItem.terminal => Icons.terminal_rounded,
  QuickPanelItem.inventory => Icons.extension_outlined,
  QuickPanelItem.remoteSessions => Icons.devices_other_rounded,
  QuickPanelItem.settings => Icons.tune_rounded,
  QuickPanelItem.quotaDashboard => Icons.data_usage_rounded,
};

class _GlassSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _GlassSection({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Material(
          color: dark
              ? Colors.white.withValues(alpha: 0.05)
              : colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: colors.outlineVariant.withValues(
                alpha: dark ? 0.24 : 0.45,
              ),
              width: 0.7,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i < children.length - 1)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: colors.outlineVariant.withValues(alpha: 0.22),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PillSegmentRow<T> extends StatelessWidget {
  final String title;
  final T selected;
  final List<(T, String)> segments;
  final ValueChanged<T> onChanged;

  const _PillSegmentRow({
    required this.title,
    required this.selected,
    required this.segments,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.06)
                  : colors.surfaceContainerHighest.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              children: [
                for (final (value, label) in segments)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => onChanged(value),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: selected == value
                              ? (dark
                                    ? Colors.white.withValues(alpha: 0.16)
                                    : colors.surface)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                fontWeight: selected == value
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: selected == value
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineSegmentTile<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final T selected;
  final List<(T, String)> segments;
  final ValueChanged<T> onChanged;

  const _InlineSegmentTile({
    required this.title,
    this.subtitle,
    required this.selected,
    required this.segments,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.bodyLarge),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: dark
                  ? Colors.white.withValues(alpha: 0.06)
                  : colors.surfaceContainerHighest.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (value, label) in segments)
                  GestureDetector(
                    onTap: () => onChanged(value),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: selected == value
                            ? (dark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : colors.surface)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: selected == value
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: selected == value
                              ? colors.onSurface
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Miniature 2x3 table thumbnail using the active theme's real table colors.
class _TableTintPreview extends StatelessWidget {
  final TableTint tint;
  final bool selected;

  const _TableTintPreview({required this.tint, required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fills = tableTintFills(
      tint,
      headerColor: colors.surfaceContainerHighest.withValues(alpha: 0.7),
      stripeColor: colors.onSurface.withValues(alpha: 0.06),
    );
    return SizedBox(
      width: 56,
      height: 36,
      child: CustomPaint(
        painter: _TableTintPainter(
          header: tint == TableTint.none ? null : fills.header,
          stripe: fills.stripe,
          line: colors.outlineVariant,
          border: selected ? colors.primary : colors.outlineVariant,
          borderWidth: selected ? 1.5 : 0.8,
        ),
      ),
    );
  }
}

class _TableTintPainter extends CustomPainter {
  final Color? header;
  final Color? stripe;
  final Color line;
  final Color border;
  final double borderWidth;

  const _TableTintPainter({
    required this.header,
    required this.stripe,
    required this.line,
    required this.border,
    required this.borderWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rowH = size.height / 3;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.save();
    canvas.clipRRect(rrect);
    final fill = Paint();
    if (header != null) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, rowH),
        fill..color = header!,
      );
    }
    if (stripe != null) {
      canvas.drawRect(
        Rect.fromLTWH(0, rowH * 2, size.width, rowH),
        fill..color = stripe!,
      );
    }
    final grid = Paint()
      ..color = line.withValues(alpha: 0.65)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    canvas.drawPath(
      Path()
        ..moveTo(size.width / 2, 0)
        ..lineTo(size.width / 2, size.height)
        ..moveTo(0, rowH)
        ..lineTo(size.width, rowH)
        ..moveTo(0, rowH * 2)
        ..lineTo(size.width, rowH * 2),
      grid,
    );
    canvas.restore();
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = border
        ..strokeWidth = borderWidth
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_TableTintPainter old) =>
      old.header != header ||
      old.stripe != stripe ||
      old.line != line ||
      old.border != border ||
      old.borderWidth != borderWidth;
}
