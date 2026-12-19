import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../../domain/agent_profile.dart';
import '../../../domain/chat_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../storage/redactor.dart';
import '../../theme/app_theme.dart';

/// Builds a concise, secret-redacted handoff prompt summarizing the current
/// conversation so another Agent backend can continue seamlessly.
String buildAgentHandoffSummary(
  ConversationRecord conversation, {
  required String sourceAgentName,
}) {
  String clip(String raw) {
    final clean = SecretRedactor.redact(raw).trim();
    return clean.length <= 400 ? clean : '${clean.substring(0, 400).trim()}…';
  }

  final buf = StringBuffer()
    ..writeln(
      'Continuing work handed off from $sourceAgentName (workspace: ${conversation.cwd ?? '/'}).',
    )
    ..writeln()
    ..writeln('Goal / Topic: ${clip(conversation.title)}');

  final userMsgs = conversation.entries
      .where((m) => m.isUser && m.body.trim().isNotEmpty)
      .toList();
  if (userMsgs.isNotEmpty) {
    final recent = userMsgs.length > 6
        ? userMsgs.sublist(userMsgs.length - 6)
        : userMsgs;
    buf
      ..writeln()
      ..writeln('Recent user requests:');
    for (final m in recent) {
      buf.writeln('- ${clip(m.body)}');
    }
  }

  final assistantMsgs = conversation.entries
      .where((m) => !m.isUser && m.body.trim().isNotEmpty)
      .toList();
  if (assistantMsgs.isNotEmpty) {
    buf
      ..writeln()
      ..writeln('Latest assistant progress:')
      ..writeln(clip(assistantMsgs.last.body));
  }

  final completedTools = conversation.entries
      .expand((m) => m.toolCalls)
      .where((t) => t.status == ToolCallStatus.completed)
      .toList();
  if (completedTools.isNotEmpty) {
    final recentTools = completedTools.length > 8
        ? completedTools.sublist(completedTools.length - 8)
        : completedTools;
    buf
      ..writeln()
      ..writeln('Completed steps:');
    for (final t in recentTools) {
      buf.writeln(
        '- ${t.verb}${t.summary.isNotEmpty ? ': ${clip(t.summary)}' : ''}',
      );
    }
  }

  final diffs = conversation.allDiffs;
  if (diffs.isNotEmpty) {
    final uniquePaths = <String>{for (final d in diffs) d.path}.take(30);
    buf
      ..writeln()
      ..writeln('Changed files:');
    for (final p in uniquePaths) {
      buf.writeln('- $p');
    }
  }

  buf
    ..writeln()
    ..writeln(
      'Please review the current workspace state and continue from here.',
    );
  return buf.toString();
}

/// Shows the "Continue in another Agent" handoff sheet.
Future<void> showAgentHandoffSheet(
  BuildContext context, {
  required ConversationRecord conversation,
  required List<AgentProfile> availableAgents,
  required AgentProfile? currentAgent,
  required void Function(AgentProfile target, String handoffPrompt) onHandoff,
}) {
  return adaptiveSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _AgentHandoffSheet(
      conversation: conversation,
      availableAgents: availableAgents,
      currentAgent: currentAgent,
      onHandoff: onHandoff,
    ),
  );
}

class _AgentHandoffSheet extends StatefulWidget {
  final ConversationRecord conversation;
  final List<AgentProfile> availableAgents;
  final AgentProfile? currentAgent;
  final void Function(AgentProfile target, String handoffPrompt) onHandoff;

  const _AgentHandoffSheet({
    required this.conversation,
    required this.availableAgents,
    required this.currentAgent,
    required this.onHandoff,
  });

  @override
  State<_AgentHandoffSheet> createState() => _AgentHandoffSheetState();
}

class _AgentHandoffSheetState extends State<_AgentHandoffSheet> {
  late final TextEditingController _briefController;
  AgentProfile? _selected;

  @override
  void initState() {
    super.initState();
    final sourceName =
        widget.currentAgent?.title ??
        widget.conversation.agentTitle ??
        'previous agent';
    _briefController = TextEditingController(
      text: buildAgentHandoffSummary(
        widget.conversation,
        sourceAgentName: sourceName,
      ),
    );
  }

  @override
  void dispose() {
    _briefController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final targets = widget.availableAgents
        .where(
          (a) =>
              widget.currentAgent == null ||
              a.executable != widget.currentAgent!.executable ||
              a.protocol != widget.currentAgent!.protocol,
        )
        .toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.swap_calls_rounded, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.handoffTitle,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              l10n.handoffSubtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (targets.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  l10n.handoffNoOtherAgents,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final target in targets)
                    ChoiceChip(
                      selected: _selected == target,
                      label: Text(
                        '${target.title} · ${protocolDisplayName(l10n, target.protocol)}',
                      ),
                      onSelected: (_) => setState(() => _selected = target),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('handoffBriefInput'),
                controller: _briefController,
                minLines: 4,
                maxLines: 10,
                style: Theme.of(context).textTheme.bodySmall,
                decoration: InputDecoration(
                  labelText: l10n.handoffBriefLabel,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const Key('handoffConfirmButton'),
                onPressed: _selected == null
                    ? null
                    : () {
                        final target = _selected!;
                        final prompt = _briefController.text.trim();
                        Navigator.of(context).pop();
                        widget.onHandoff(target, prompt);
                      },
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text(l10n.handoffStartAction),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
