import '../state/command_policy_engine.dart';

enum AccessLevel { read, ask, smart, full }

/// Applies to actions intercepted before execution. A remote CLI may enforce a
/// tighter policy, or may not expose an approval protocol at all.
class PermissionBroker {
  final CommandPolicyEngine policy;
  const PermissionBroker(this.policy);
  static bool lowRisk(String cmd) =>
      RegExp(r'^(pwd|whoami|uname( -[asrm])?|date|ls( -[laht]+)?)$')
          .hasMatch(cmd.trim()) &&
      !cmd.contains('\n');
  ({CommandRuleAction action, String source}) scan(
    String command, {
    required AccessLevel level,
    required bool strict,
    bool human = false,
    bool fileWrite = false,
  }) {
    final rule = policy.evaluate(
      command,
      strictDeny: strict || level == AccessLevel.read,
      chatAutoApprove: false,
    );
    if (rule.action == CommandRuleAction.deny) return rule;
    if (human ||
        rule.action == CommandRuleAction.ask && rule.source != 'default') {
      return (action: CommandRuleAction.ask, source: 'explicit');
    }
    if (level == AccessLevel.full && (fileWrite || lowRisk(command)) ||
        level == AccessLevel.smart && !fileWrite && lowRisk(command)) {
      return (action: CommandRuleAction.allow, source: 'scoped-${level.name}');
    }
    return (action: CommandRuleAction.ask, source: 'review');
  }
}
