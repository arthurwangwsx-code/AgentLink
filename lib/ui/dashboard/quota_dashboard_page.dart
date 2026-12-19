import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../domain/chat_models.dart';
import '../../domain/quota_models.dart';
import '../../l10n/app_localizations.dart';
import '../../state/chat_controller.dart';
import '../../state/quota_controller.dart';
import '../settings/settings_widgets.dart';

class QuotaDashboardPage extends StatefulWidget {
  const QuotaDashboardPage({
    super.key,
    required this.chat,
    required this.onSelect,
    this.initialHostKey,
  });

  final ChatController chat;
  final ValueChanged<AgentQuotaTarget> onSelect;
  final String? initialHostKey;

  @override
  State<QuotaDashboardPage> createState() => _QuotaDashboardPageState();
}

class _QuotaDashboardPageState extends State<QuotaDashboardPage> {
  int _days = 7;
  bool _refreshing = false;
  String? _selectedHostKey;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _selectedHostKey = widget.initialHostKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chat = widget.chat;
      final target = chat.quotaTargetFor(chat.activeConversation);
      if (target != null &&
          chat.connection.isHostConnected(target.host.hostKey)) {
        unawaited(chat.quota.refresh(chat.connection, target, force: false));
      }
    });
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _refreshAll(List<AgentQuotaTarget> targets) async {
    setState(() => _refreshing = true);
    try {
      await Future.wait(
        targets.map(
          (t) => widget.chat.quota.refresh(widget.chat.connection, t),
        ),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final chat = widget.chat;
    final quota = chat.quota;
    return ListenableBuilder(
      listenable: Listenable.merge([chat, chat.connection, quota]),
      builder: (context, _) {
        final targets = chat.quotaTargets;
        final hostLabels = <String, String>{};
        for (final t in targets) {
          hostLabels.putIfAbsent(t.host.hostKey, () => t.host.displayLabel);
        }
        final activeHostFilter =
            _selectedHostKey != null &&
                hostLabels.containsKey(_selectedHostKey)
            ? _selectedHostKey
            : null;
        final visibleTargets = activeHostFilter == null
            ? targets
            : targets
                  .where((t) => t.host.hostKey == activeHostFilter)
                  .toList();
        final zh = Localizations.localeOf(context).languageCode == 'zh';
        final cutoff = _days == 0
            ? 0
            : DateTime.now()
                  .subtract(Duration(days: _days))
                  .millisecondsSinceEpoch;
        final conversations = <String, List<ConversationRecord>>{};
        for (final record in chat.sortedConversations) {
          final key = chat.quotaTargetFor(record)?.key;
          if (key != null) (conversations[key] ??= []).add(record);
        }
        final canRefresh =
            !chat.connection.isDemoMode &&
            visibleTargets.any(
              (target) =>
                  target.host.fingerprint.isNotEmpty &&
                  QuotaController.supported(target),
            );
        return SettingsPageScaffold(
          title: loc.quotaDashboardTitle,
          actions: [
            IconButton(
              tooltip: loc.quotaRefreshAll,
              onPressed: !canRefresh || _refreshing
                  ? null
                  : () => _refreshAll(visibleTargets),
              icon: const Icon(Icons.refresh),
            ),
          ],
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            children: [
              if (hostLabels.isNotEmpty) ...[
                IosHostPillBar(
                  items: [
                    IosPillItem(
                      key: const Key('quotaHostFilter_all'),
                      label: zh ? '全部主机' : 'All hosts',
                      selected: activeHostFilter == null,
                      onTap: () => setState(() => _selectedHostKey = null),
                    ),
                    for (final entry in hostLabels.entries)
                      IosPillItem(
                        key: Key('quotaHostFilter_${entry.key}'),
                        label: entry.value,
                        selected: activeHostFilter == entry.key,
                        onTap: () =>
                            setState(() => _selectedHostKey = entry.key),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              CupertinoSlidingSegmentedControl<int>(
                groupValue: _days,
                children: {
                  7: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Text(loc.quotaSevenDays),
                  ),
                  30: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Text(loc.quotaThirtyDays),
                  ),
                  0: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Text(loc.quotaAllTime),
                  ),
                },
                onValueChanged: (days) {
                  if (days != null) setState(() => _days = days);
                },
              ),
              const SizedBox(height: 10),
              Text(
                loc.quotaLocalUsage,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              if (_refreshing) const LinearProgressIndicator(),
              if (visibleTargets.isEmpty) ListTile(title: Text(loc.quotaNoAgents)),
              for (final target in visibleTargets)
                Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        title: Text(
                          '${target.agent.title} · ${target.host.displayLabel}',
                        ),
                        subtitle: Text(
                          quota.snapshot(target)?.plan ??
                              target.agent.executable,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.arrow_forward_rounded),
                          tooltip: loc.quotaSwitchAgent,
                          onPressed: () => widget.onSelect(target),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (QuotaController.supported(target) ||
                                quota.snapshot(target) != null)
                              QuotaWindows(snapshot: quota.snapshot(target)),
                            if (quota.refreshing(target))
                              const LinearProgressIndicator(),
                            if (quota.failed(target))
                              Text(loc.quotaRefreshFailed),
                            _LocalUsage(
                              cutoff: cutoff,
                              conversations:
                                  conversations[target.key] ?? const [],
                            ),
                            if (canRefresh &&
                                QuotaController.supported(target) &&
                                target.host.fingerprint.isNotEmpty)
                              TextButton.icon(
                                icon: const Icon(Icons.refresh),
                                label: Text(loc.refreshAction),
                                onPressed:
                                    quota.refreshing(target) || _refreshing
                                    ? null
                                    : () => quota.refresh(
                                        chat.connection,
                                        target,
                                      ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class QuotaWindows extends StatelessWidget {
  const QuotaWindows({super.key, required this.snapshot});

  final AgentQuotaSnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final windows = snapshot?.windows ?? const <QuotaWindow>[];
    final now = DateTime.now();
    final format = MaterialLocalizations.of(context);
    if (windows.isEmpty) return Text(loc.quotaNoSnapshot);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (snapshot != null)
          Text(
            '${Localizations.localeOf(context).languageCode == "zh" ? "账号额度 · 已使用" : "Account quota · Used"} · ${format.formatTimeOfDay(TimeOfDay.fromDateTime(snapshot!.observedAt.toLocal()))}',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        for (final window in windows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    window.bucket,
                    if (window.minutes case final minutes?)
                      loc.quotaWindowMinutes(minutes),
                    if (window.usedFraction case final used?)
                      '${(used * 100).round()}%',
                    if (window.reached) loc.quotaLimitReached,
                  ].join(' · '),
                ),
                if (window.usedFraction case final used?)
                  LinearProgressIndicator(
                    value: used,
                    semanticsLabel: window.bucket,
                  ),
                if (window.resetsAt?.toLocal() case final reset?)
                  Text(
                    reset.isAfter(now)
                        ? loc.quotaResetsAt(
                            '${format.formatShortDate(reset)} ${format.formatTimeOfDay(TimeOfDay.fromDateTime(reset))}',
                          )
                        : loc.quotaRefreshNeeded,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LocalUsage extends StatelessWidget {
  const _LocalUsage({required this.conversations, required this.cutoff});

  final List<ConversationRecord> conversations;
  final int cutoff;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    var events = 0;
    var tokens = 0;
    double? cost;
    for (final record in conversations) {
      for (final message in record.entries) {
        final usage = message.turnUsage;
        if (usage == null || message.timestampMs < cutoff) continue;
        events++;
        tokens += usage.totalTokens;
        if (usage.costUsd case final value?) cost = (cost ?? 0) + value;
      }
    }
    return Text(
      events == 0
          ? loc.usageUnavailableHint
          : [
              loc.quotaTokenTotal(TokenUsageSnapshot.formatCount(tokens)),
              if (cost != null) 'USD ${cost.toStringAsFixed(4)}',
            ].join(' · '),
    );
  }
}
