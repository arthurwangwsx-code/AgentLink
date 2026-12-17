import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/redactor.dart';

enum CommandRuleAction {
  allow('allow'),
  ask('ask'),
  deny('deny');

  final String wireName;
  const CommandRuleAction(this.wireName);

  static CommandRuleAction parse(String? raw) {
    for (final v in values) {
      if (v.wireName == raw) return v;
    }
    return CommandRuleAction.ask;
  }
}

class CommandPolicyRule {
  final String id;
  final String pattern;
  final CommandRuleAction action;
  final String description;
  final bool isBuiltIn;
  final bool isHardGuardrail;

  const CommandPolicyRule({
    required this.id,
    required this.pattern,
    required this.action,
    this.description = '',
    this.isBuiltIn = false,
    this.isHardGuardrail = false,
  });

  bool matches(String command) {
    final normalized = command.trim();
    if (normalized.isEmpty) return false;
    try {
      return RegExp(pattern, caseSensitive: false).hasMatch(normalized);
    } catch (_) {
      return normalized.toLowerCase().contains(pattern.toLowerCase());
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'pattern': pattern,
    'action': action.wireName,
    if (description.isNotEmpty) 'description': description,
  };

  factory CommandPolicyRule.fromJson(Map<String, dynamic> json) =>
      CommandPolicyRule(
        id: json['id'] as String? ?? '',
        pattern: json['pattern'] as String? ?? '',
        action: CommandRuleAction.parse(json['action'] as String?),
        description: json['description'] as String? ?? '',
      );
}

class AuditLogEntry {
  final int timestampMs;
  final String commandSummary;
  final CommandRuleAction decision;
  final String source; // 'guardrail' | 'rule' | 'user' | 'auto_chat' | 'strict'

  const AuditLogEntry({
    required this.timestampMs,
    required this.commandSummary,
    required this.decision,
    required this.source,
  });

  Map<String, dynamic> toJson() => {
    'ts': timestampMs,
    'cmd': commandSummary,
    'decision': decision.wireName,
    'source': source,
  };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) => AuditLogEntry(
    timestampMs: json['ts'] as int? ?? 0,
    commandSummary: json['cmd'] as String? ?? '',
    decision: CommandRuleAction.parse(json['decision'] as String?),
    source: json['source'] as String? ?? 'user',
  );
}

/// Evaluates remote agent tool commands against mandatory destructive
/// guardrails, user rules, optional read-only auto-allow, and records a
/// redacted local audit log.
class CommandPolicyEngine extends ChangeNotifier {
  static const _rulesKey = 'commandPolicyRulesV1';
  static const _readOnlyAutoKey = 'commandAutoAllowReadOnlyV1';
  static const _auditLogKey = 'commandAuditLogV1';
  static const int maxAuditEntries = 500;

  /// Hard guardrails that can NEVER be bypassed by per-chat auto-approve.
  static const List<CommandPolicyRule> builtInGuardrails = [
    CommandPolicyRule(
      id: 'guard_rm_root',
      pattern: r'\brm\s+(-[a-zA-Z]*r[a-zA-Z]*f|-[a-zA-Z]*f[a-zA-Z]*r)\s+(/|~|\$HOME)(\s|$)',
      action: CommandRuleAction.deny,
      description: 'Block recursive deletion of root or home directory',
      isBuiltIn: true,
      isHardGuardrail: true,
    ),
    CommandPolicyRule(
      id: 'guard_git_force_push',
      pattern: r'\bgit\s+push\b.*(--force|-f\b)',
      action: CommandRuleAction.ask,
      description: 'Require explicit confirmation for git force push',
      isBuiltIn: true,
      isHardGuardrail: true,
    ),
    CommandPolicyRule(
      id: 'guard_mkfs_dd',
      pattern: r'\b(mkfs(\.[a-z0-9]+)?|dd\s+if=)',
      action: CommandRuleAction.deny,
      description: 'Block raw disk formatting / dd writes',
      isBuiltIn: true,
      isHardGuardrail: true,
    ),
    CommandPolicyRule(
      id: 'guard_ssh_keys',
      pattern: r'(\.ssh/authorized_keys|chmod\s+-R\s+777\s+/)',
      action: CommandRuleAction.ask,
      description: 'Protect SSH authorized_keys and root permissions',
      isBuiltIn: true,
      isHardGuardrail: true,
    ),
    CommandPolicyRule(
      id: 'guard_sudo',
      pattern: r'(^|\s|&&|\|\||;)sudo\s+',
      action: CommandRuleAction.ask,
      description: 'Require explicit confirmation for sudo commands',
      isBuiltIn: true,
      isHardGuardrail: true,
    ),
  ];

  static const List<CommandPolicyRule> safeReadOnlyRules = [
    CommandPolicyRule(
      id: 'ro_git_inspect',
      pattern: r'^git\s+(status|diff|log|branch|show)\b',
      action: CommandRuleAction.allow,
      description: 'Read-only git inspection',
      isBuiltIn: true,
    ),
    CommandPolicyRule(
      id: 'ro_fs_inspect',
      pattern: r'^(ls|pwd|rg|grep|find|cat|head|tail|wc)\b',
      action: CommandRuleAction.allow,
      description: 'Read-only file inspection',
      isBuiltIn: true,
    ),
  ];

  final List<CommandPolicyRule> customRules = [];
  final List<AuditLogEntry> auditLog = [];
  bool autoAllowReadOnly = false;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      autoAllowReadOnly = prefs.getBool(_readOnlyAutoKey) ?? false;
      final rawRules = prefs.getStringList(_rulesKey) ?? const [];
      customRules
        ..clear()
        ..addAll(
          rawRules
              .map((s) {
                try {
                  return CommandPolicyRule.fromJson(
                    jsonDecode(s) as Map<String, dynamic>,
                  );
                } catch (_) {
                  return null;
                }
              })
              .whereType<CommandPolicyRule>()
              .where((r) => r.pattern.isNotEmpty),
        );
      final rawAudit = prefs.getStringList(_auditLogKey) ?? const [];
      auditLog
        ..clear()
        ..addAll(
          rawAudit
              .map((s) {
                try {
                  return AuditLogEntry.fromJson(
                    jsonDecode(s) as Map<String, dynamic>,
                  );
                } catch (_) {
                  return null;
                }
              })
              .whereType<AuditLogEntry>(),
        );
      notifyListeners();
    } catch (_) {}
  }

  /// Evaluates [command] and returns `(action, source)`.
  ({CommandRuleAction action, String source}) evaluate(
    String command, {
    required bool strictDeny,
    required bool chatAutoApprove,
  }) {
    // 1. Strict global read-only mode denies everything.
    if (strictDeny) {
      return (action: CommandRuleAction.deny, source: 'strict');
    }

    // 2. Hard destructive guardrails ALWAYS take precedence over auto-approve.
    for (final guard in builtInGuardrails) {
      if (guard.matches(command)) {
        return (action: guard.action, source: 'guardrail');
      }
    }

    // 3. User custom rules (ordered).
    for (final rule in customRules) {
      if (rule.matches(command)) {
        return (action: rule.action, source: 'rule');
      }
    }

    // 4. Optional built-in safe read-only allowlist (single simple command).
    if (autoAllowReadOnly && !_containsShellChain(command)) {
      for (final ro in safeReadOnlyRules) {
        if (ro.matches(command)) {
          return (action: CommandRuleAction.allow, source: 'readonly');
        }
      }
    }

    // 5. Per-chat auto-approve (only reached if no guardrail blocked it).
    if (chatAutoApprove) {
      return (action: CommandRuleAction.allow, source: 'auto_chat');
    }

    return (action: CommandRuleAction.ask, source: 'default');
  }

  static bool _containsShellChain(String cmd) =>
      RegExp(r'[;&|`$<>]|\n').hasMatch(cmd);

  Future<void> setAutoAllowReadOnly(bool value) async {
    if (autoAllowReadOnly == value) return;
    autoAllowReadOnly = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_readOnlyAutoKey, value);
    } catch (_) {}
  }

  Future<void> addRule(CommandPolicyRule rule) async {
    customRules.add(rule);
    notifyListeners();
    await _persistRules();
  }

  Future<void> deleteRule(String id) async {
    customRules.removeWhere((r) => r.id == id);
    notifyListeners();
    await _persistRules();
  }

  Future<void> recordAudit({
    required String command,
    required CommandRuleAction decision,
    required String source,
  }) async {
    final redacted = SecretRedactor.redact(command).trim();
    final clipped = redacted.length > 200
        ? '${redacted.substring(0, 200)}…'
        : redacted;
    auditLog.insert(
      0,
      AuditLogEntry(
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        commandSummary: clipped,
        decision: decision,
        source: source,
      ),
    );
    if (auditLog.length > maxAuditEntries) {
      auditLog.removeRange(maxAuditEntries, auditLog.length);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _auditLogKey,
        auditLog.map((e) => jsonEncode(e.toJson())).toList(),
      );
    } catch (_) {}
  }

  Future<void> clearAuditLog() async {
    auditLog.clear();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_auditLogKey);
    } catch (_) {}
  }

  Future<void> _persistRules() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _rulesKey,
        customRules.map((r) => jsonEncode(r.toJson())).toList(),
      );
    } catch (_) {}
  }
}
