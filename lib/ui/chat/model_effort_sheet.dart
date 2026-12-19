import 'package:adaptive_ui/symbols.dart';
import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../state/agent_controls.dart';
import '../../l10n/app_localizations.dart';
import '../../state/connection_controller.dart';

Future<void> showModelEffortSheet(
  BuildContext context, {
  required ConnectionController connection,
  bool permissions = false,
}) {
  return adaptiveSheet<void>(
    context: context,
    requestFocus: false,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black26,
    builder: (_) => _Controls(connection, permissions),
  );
}

class _Controls extends StatefulWidget {
  final ConnectionController connection;
  final bool permissions;
  const _Controls(this.connection, this.permissions);
  @override
  State<_Controls> createState() => _ControlsState();
}

class _ControlsState extends State<_Controls> {
  bool advanced = false, save = false, busy = false, failed = false;
  ControlKind? selecting;
  String query = '';
  int? preview;
  late final host = widget.connection.verifiedHost?.poolKey;
  late final agent = widget.connection.selectedAgent;
  static final _recent = Expando<Map<String, List<String>>>();
  List<String> get recent => (_recent[widget.connection] ??= {}).putIfAbsent(
    '${widget.connection.verifiedHost?.hostKey}|${widget.connection.currentBackendId}|${agent?.cwd}',
    () => [],
  );
  Future<void> apply(AgentControlSpec spec, String id) async {
    if (busy ||
        !spec.enabled ||
        agent != widget.connection.selectedAgent ||
        host != widget.connection.verifiedHost?.poolKey) {
      return;
    }
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      await spec.applyControl(id, saveAsDefault: save);
      if (!mounted) return;
      if (spec.kind == ControlKind.model) {
        recent.remove(id);
        recent.insert(0, id);
        if (recent.length > 4) recent.removeLast();
      }
      setState(() {
        selecting = null;
        query = '';
      });
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          preview = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final colors = Theme.of(context).colorScheme;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    String title(ControlKind kind) => switch (kind) {
      ControlKind.model => zh ? '模型' : 'Model',
      ControlKind.effort => zh ? '思考强度' : 'Reasoning',
      ControlKind.mode => l.permissionModeSectionTitle,
      ControlKind.speed => zh ? '速度' : 'Speed',
    };
    String label(String value) => zh
        ? const {
                'low': '低',
                'medium': '中',
                'high': '高',
                'xhigh': '极高',
                'max': '最高',
                'minimal': '最低',
              }[value.toLowerCase()] ??
              value
        : value;
    return ListenableBuilder(
      listenable: widget.connection,
      builder: (context, _) {
        final all = widget.connection.controls
            .where((s) => (s.kind == ControlKind.mode) == widget.permissions)
            .toList();
        final effort = all
            .where((s) => s.kind == ControlKind.effort)
            .firstOrNull;
        final model = all.where((s) => s.kind == ControlKind.model).firstOrNull;
        final pick = all.where((s) => s.kind == selecting).firstOrNull;
        final quick = !advanced && effort != null && effort.options.length > 1;
        final i = effort == null
            ? 0
            : (preview ??
                      effort.options.indexWhere((e) => e.id == effort.value))
                  .clamp(0, effort.options.length - 1);
        final choices =
            pick?.options
                .where(
                  (e) => e.label.toLowerCase().contains(query.toLowerCase()),
                )
                .toList() ??
            [];
        if (pick?.kind == ControlKind.model) {
          final order = [pick!.value, ...recent];
          int rank(String id) => order.contains(id)
              ? order.indexOf(id)
              : order.length + pick.options.indexWhere((o) => o.id == id);
          choices.sort((a, b) => rank(a.id).compareTo(rank(b.id)));
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            0,
            12,
            MediaQuery.viewInsetsOf(context).bottom + 10,
          ),
          child: SafeArea(
            top: false,
            child: Material(
              color: ios ? colors.surfaceContainerLow : colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    if (widget.connection.showingCachedCapabilities)
                      Text(l.cachedTokensLabel),
                    if (busy) const LinearProgressIndicator(),
                    if (failed)
                      Text(
                        zh ? '切换失败，请重试' : 'Change failed. Try again.',
                        style: TextStyle(color: colors.error),
                      ),
                    if (all.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(l.connectBeforeMessaging),
                      )
                    else if (pick != null) ...[
                      ListTile(
                        leading: const PlatformIcon(
                          Icons.chevron_left,
                          size: 17,
                        ),
                        title: Text(title(pick.kind)),
                        onTap: () {
                          setState(() {
                            selecting = null;
                            query = '';
                          });
                        },
                      ),
                      if (pick.options.length > 6)
                        TextField(
                          onChanged: (v) => setState(() => query = v),
                          decoration: InputDecoration(
                            prefixIcon: const PlatformIcon(
                              Icons.search_rounded,
                              size: 18,
                            ),
                            hintText: MaterialLocalizations.of(context)
                                .searchFieldLabel,
                          ),
                        ),
                      for (final option in choices)
                        ListTile(
                          key: ValueKey('${pick.kind.name}Option_${option.id}'),
                          leading: option.risky
                              ? Icon(
                                  Icons.warning_amber_rounded,
                                  color: colors.error,
                                )
                              : null,
                          title: Text(label(option.label)),
                          trailing: option.id == pick.value
                              ? const PlatformIcon(
                                  Icons.check_rounded,
                                  size: 18,
                                )
                              : null,
                          onTap: busy ? null : () => apply(pick, option.id),
                        ),
                    ] else if (quick) ...[
                      TextButton.icon(
                        key: const Key('advancedControls'),
                        onPressed: () => setState(() => advanced = true),
                        label: const PlatformIcon(
                          Icons.chevron_right_rounded,
                          size: 14,
                        ),
                        icon: Text(
                          [
                            if (model != null) model.label,
                            label(effort.options[i].label),
                          ].join(' · '),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 6,
                          trackShape: const RoundedRectSliderTrackShape(),
                          inactiveTrackColor: Colors.transparent,
                          activeTrackColor: Colors.transparent,
                          tickMarkShape: const RoundSliderTickMarkShape(
                            tickMarkRadius: 4.5,
                          ),
                          activeTickMarkColor: colors.outlineVariant,
                          inactiveTickMarkColor: colors.outlineVariant,
                          thumbShape: _RingThumb(colors.surface),
                        ),
                        child: Slider(
                          key: const Key('effortSlider'),
                          value: i.toDouble(),
                          max: effort.options.length - 1.0,
                          divisions: effort.options.length - 1,
                          semanticFormatterCallback: (v) =>
                              label(effort.options[v.round()].label),
                          onChanged: busy || !effort.enabled
                              ? null
                              : (v) => setState(() => preview = v.round()),
                          onChangeEnd: (v) =>
                              apply(effort, effort.options[v.round()].id),
                        ),
                      ),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          widget.permissions
                              ? l.permissionModeSectionTitle
                              : zh
                              ? '高级'
                              : 'Advanced',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Material(
                        color: ios
                            ? colors.surfaceContainerLowest
                            : colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(20),
                        child: Column(
                          children: [
                            for (final s in all) ...[
                              if (ios && s != all.first)
                                Divider(
                                  indent: 16,
                                  height: 1,
                                  color: colors.outlineVariant.withValues(
                                    alpha: .5,
                                  ),
                                ),
                              ListTile(
                                key: ValueKey('control-${s.kind.name}'),
                                title: Text(title(s.kind)),
                                subtitle:
                                    s.availability ==
                                        ControlAvailability.unavailable
                                    ? Text(l.connectBeforeMessaging)
                                    : null,
                                trailing: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth:
                                        MediaQuery.sizeOf(context).width * .49,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          label(s.label),
                                          maxLines: 2,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyLarge
                                              ?.copyWith(
                                                color: s.enabled
                                                    ? colors.primary
                                                    : colors.onSurfaceVariant,
                                              ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (s.enabled)
                                        const Padding(
                                          padding: EdgeInsets.only(left: 6),
                                          child: PlatformIcon(
                                            Icons.unfold_more,
                                            size: 13,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                onTap: !s.enabled || busy
                                    ? null
                                    : () => setState(() {
                                        selecting = s.kind;
                                        query = '';
                                      }),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (all.any((s) => s.enabled))
                        SwitchListTile.adaptive(
                          title: Text(l.saveAsBackendDefault),
                          value: save,
                          onChanged: (v) => setState(() => save = v),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RingThumb extends RoundSliderThumbShape {
  final Color surface;
  const _RingThumb(this.surface) : super(enabledThumbRadius: 18);
  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final color = Color.lerp(
      sliderTheme.disabledThumbColor,
      sliderTheme.thumbColor,
      enableAnimation.value,
    )!;
    context.canvas.drawCircle(center, 17, Paint()..color = color);
    context.canvas.drawCircle(center, 14, Paint()..color = surface);
  }
}
