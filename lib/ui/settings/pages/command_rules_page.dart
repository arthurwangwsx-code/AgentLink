import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../state/command_policy_engine.dart';

/// Manage granular command protection rules (`allow` / `ask` / `deny`) and
/// inspect the local redacted tool-permission audit log.
class CommandRulesPage extends StatefulWidget {
  final CommandPolicyEngine engine;

  const CommandRulesPage({super.key, required this.engine});

  @override
  State<CommandRulesPage> createState() => _CommandRulesPageState();
}

class _CommandRulesPageState extends State<CommandRulesPage> {
  Future<void> _addRuleDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final pattern = TextEditingController();
    final desc = TextEditingController();
    var action = CommandRuleAction.ask;

    final created = await showDialog<CommandPolicyRule>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(l10n.addCommandRuleAction),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pattern,
                autofocus: true,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: l10n.commandPatternLabel,
                  hintText: r'^npm\s+test\b',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: desc,
                decoration: InputDecoration(labelText: l10n.ruleDescriptionLabel),
              ),
              const SizedBox(height: 10),
              SegmentedButton<CommandRuleAction>(
                segments: [
                  ButtonSegment(
                    value: CommandRuleAction.allow,
                    label: Text(l10n.ruleActionAllow),
                  ),
                  ButtonSegment(
                    value: CommandRuleAction.ask,
                    label: Text(l10n.ruleActionAsk),
                  ),
                  ButtonSegment(
                    value: CommandRuleAction.deny,
                    label: Text(l10n.ruleActionDeny),
                  ),
                ],
                selected: {action},
                onSelectionChanged: (s) => setLocal(() => action = s.first),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(l10n.cancelAction),
            ),
            FilledButton(
              onPressed: () {
                final pat = pattern.text.trim();
                if (pat.isEmpty) return;
                Navigator.pop(
                  dialog,
                  CommandPolicyRule(
                    id: 'rule_${DateTime.now().microsecondsSinceEpoch}',
                    pattern: pat,
                    action: action,
                    description: desc.text.trim(),
                  ),
                );
              },
              child: Text(l10n.saveAction),
            ),
          ],
        ),
      ),
    );
    pattern.dispose();
    desc.dispose();
    if (created != null) {
      await widget.engine.addRule(created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 2,
      child: ListenableBuilder(
        listenable: widget.engine,
        builder: (context, _) {
          return Scaffold(
            appBar: AppBar(
              title: Text(l10n.commandRulesTitle),
              bottom: TabBar(
                tabs: [
                  Tab(text: l10n.rulesTabLabel),
                  Tab(text: '${l10n.auditLogTabLabel} (${widget.engine.auditLog.length})'),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: l10n.addCommandRuleAction,
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () => _addRuleDialog(context),
                ),
              ],
            ),
            body: TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: colors.surfaceContainerLow,
                      child: SwitchListTile.adaptive(
                        key: const Key('autoAllowReadOnlySwitch'),
                        title: Text(l10n.autoAllowReadOnlyTitle),
                        subtitle: Text(l10n.autoAllowReadOnlyDesc),
                        value: widget.engine.autoAllowReadOnly,
                        onChanged: widget.engine.setAutoAllowReadOnly,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      l10n.builtInGuardrailsSection.toUpperCase(),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final guard in CommandPolicyEngine.builtInGuardrails)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          guard.action == CommandRuleAction.deny
                              ? Icons.block_rounded
                              : Icons.shield_outlined,
                          size: 18,
                          color: guard.action == CommandRuleAction.deny
                              ? colors.error
                              : Colors.amber.shade700,
                        ),
                        title: Text(
                          guard.description,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          guard.pattern,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                          ),
                        ),
                      ),
                    if (widget.engine.customRules.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        l10n.customRulesSection.toUpperCase(),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          letterSpacing: 0.8,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final rule in widget.engine.customRules)
                        ListTile(
                          dense: true,
                          leading: Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(rule.action.wireName.toUpperCase()),
                          ),
                          title: Text(
                            rule.pattern,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                          subtitle: rule.description.isEmpty
                              ? null
                              : Text(rule.description),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, size: 18),
                            onPressed: () => widget.engine.deleteRule(rule.id),
                          ),
                        ),
                    ],
                  ],
                ),
                // Audit log tab
                Column(
                  children: [
                    if (widget.engine.auditLog.isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: widget.engine.clearAuditLog,
                          icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                          label: Text(l10n.clearAction),
                        ),
                      ),
                    Expanded(
                      child: widget.engine.auditLog.isEmpty
                          ? Center(
                              child: Text(
                                l10n.auditLogEmpty,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            )
                          : ListView.separated(
                              itemCount: widget.engine.auditLog.length,
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final entry = widget.engine.auditLog[index];
                                final dt = DateTime.fromMillisecondsSinceEpoch(
                                  entry.timestampMs,
                                ).toLocal();
                                final stamp =
                                    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
                                return ListTile(
                                  dense: true,
                                  leading: Icon(
                                    entry.decision == CommandRuleAction.allow
                                        ? Icons.check_circle_outline_rounded
                                        : Icons.block_rounded,
                                    size: 18,
                                    color:
                                        entry.decision == CommandRuleAction.allow
                                        ? Colors.green.shade600
                                        : colors.error,
                                  ),
                                  title: Text(
                                    entry.commandSummary,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                    ),
                                  ),
                                  subtitle: Text('$stamp · ${entry.source}'),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
