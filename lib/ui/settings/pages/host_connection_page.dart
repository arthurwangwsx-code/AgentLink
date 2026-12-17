import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/agent_profile.dart';
import '../../../domain/host_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../theme/app_theme.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'agents_backends_page.dart';

class HostConnectionPage extends StatefulWidget {
  final ConnectionController connection;
  final bool chatRunning;
  final HostProfile? initialHost;
  final ValueChanged<AgentProfile> onOpenAgent;

  const HostConnectionPage({
    super.key,
    required this.connection,
    required this.chatRunning,
    required this.onOpenAgent,
    this.initialHost,
  });

  @override
  State<HostConnectionPage> createState() => _HostConnectionPageState();
}

class _HostConnectionPageState extends State<HostConnectionPage> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _user = TextEditingController();
  final _pin = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    final seed = widget.initialHost ?? widget.connection.verifiedHost;
    if (seed != null) {
      _applyHostToFields(seed, clearPassword: false);
      if (widget.initialHost == null) {
        _password.text = widget.connection.currentPassword;
      }
    }
  }

  void _applyHostToFields(HostProfile target, {bool clearPassword = true}) {
    _host.text = target.host;
    _port.text = '${target.port}';
    _user.text = target.user;
    _pin.text = target.fingerprint;
    if (clearPassword) _password.clear();
  }

  HostProfile get _target => HostProfile(
    _host.text.trim(),
    int.tryParse(_port.text.trim()) ?? 0,
    _user.text.trim(),
    _pin.text.trim(),
  );

  void _onEndpointChanged({bool clearPin = false}) {
    if (clearPin) {
      _pin.clear();
      _password.clear();
    }
    widget.connection.invalidateSession(clearHost: true);
    setState(() {});
  }

  Future<void> _confirmForgetHost(HostProfile target) async {
    final l10n = AppLocalizations.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.forgetHostTitle),
        content: Text(l10n.forgetHostBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.forgetAction),
          ),
        ],
      ),
    );
    if (yes == true && mounted) {
      final matchesCurrent = _target.hostKey == target.hostKey;
      await widget.connection.forgetHost(target);
      if (matchesCurrent && mounted) {
        setState(() {
          _pin.clear();
          _password.clear();
        });
      }
    }
  }

  Future<void> _connectWithTofu() async {
    final l10n = AppLocalizations.of(context);
    final target = _target;
    final password = _password.text;
    if (!target.isValidEndpoint || password.isEmpty) return;

    // Never allow TOFU bypass if this host is already saved with a pinned key.
    final saved = widget.connection.savedHosts[target.hostKey];
    if (saved != null && saved.fingerprint.isNotEmpty) {
      setState(() => _pin.text = saved.fingerprint);
      await widget.connection.testAndDiscover(
        target.pinned(saved.fingerprint),
        password,
      );
      return;
    }

    final offered = await widget.connection.probeFingerprintForTofu(target);
    if (!mounted || offered == null) return;

    final trusted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.tofuDialogTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.tofuDialogBody),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(
                  dialog,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                offered,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancelAction),
          ),
          FilledButton(
            key: const Key('tofuConfirm'),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.tofuTrustAndContinue),
          ),
        ],
      ),
    );
    if (trusted != true || !mounted) return;
    setState(() => _pin.text = offered);
    await widget.connection.testAndDiscover(target.pinned(offered), password);
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _user, _pin, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.connection,
      builder: (context, _) {
        final conn = widget.connection;
        final valid = _target.isValidEndpoint;
        final canTest =
            valid &&
            !conn.busy &&
            !widget.chatRunning &&
            _pin.text.trim().isNotEmpty &&
            _password.text.isNotEmpty;

        return Scaffold(
          appBar: AppBar(title: Text(l10n.settingsEntryHostConnection)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
              children: [
                if (conn.savedHosts.isNotEmpty) ...[
                  SettingsSectionGroup(
                    title: l10n.savedHostsSection,
                    children: [
                      for (final host in conn.savedHosts.values)
                        ListTile(
                          leading: Icon(
                            Icons.dns_outlined,
                            color: conn.verifiedHost?.hostKey == host.hostKey
                                ? colors.primary
                                : colors.onSurfaceVariant,
                          ),
                          title: Text(host.host),
                          subtitle: Text('${host.user}:${host.port}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.link_off_outlined),
                            tooltip: l10n.forgetHostTooltip,
                            onPressed: () => _confirmForgetHost(host),
                          ),
                          onTap: () {
                            conn.invalidateSession(clearHost: true);
                            setState(() => _applyHostToFields(host));
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
                  child: Text(
                    l10n.configureHostSection,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _field(
                          _host,
                          l10n.hostAddressLabel,
                          fieldId: 'host',
                          onChange: (_) => _onEndpointChanged(clearPin: true),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: _field(
                                _user,
                                l10n.usernameLabel,
                                fieldId: 'user',
                                onChange: (_) =>
                                    _onEndpointChanged(clearPin: true),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _field(
                                _port,
                                l10n.portLabel,
                                fieldId: 'port',
                                number: true,
                                onChange: (_) =>
                                    _onEndpointChanged(clearPin: true),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const Key('sshVerify'),
                          onPressed: !valid || conn.busy || widget.chatRunning
                              ? null
                              : () => conn.verifyFingerprint(_target),
                          icon: const Icon(Icons.shield_outlined, size: 18),
                          label: Text(l10n.verifyFingerprintAction),
                        ),
                        if (conn.observedFingerprint != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest.withValues(
                                alpha: 0.45,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: SelectableText(
                                    conn.observedFingerprint!,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: l10n.copyCode,
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.copy_rounded,
                                    size: 16,
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text: conn.observedFingerprint!,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.fingerprintCompareHint,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                        const SizedBox(height: 10),
                        _field(
                          _pin,
                          l10n.verifiedFingerprintLabel,
                          fieldId: 'pin',
                          onChange: (_) => _onEndpointChanged(),
                        ),
                        const SizedBox(height: 10),
                        _field(
                          _password,
                          l10n.passwordLabel,
                          fieldId: 'password',
                          secret: true,
                          onChange: (_) => _onEndpointChanged(),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          key: const Key('sshTest'),
                          onPressed: canTest
                              ? () => conn.testAndDiscover(
                                  _target,
                                  _password.text,
                                )
                              : null,
                          icon: const Icon(Icons.manage_search_rounded),
                          label: Text(l10n.testAndDiscoverAction),
                        ),
                        if (valid &&
                            !conn.busy &&
                            !widget.chatRunning &&
                            _pin.text.trim().isEmpty &&
                            _password.text.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          FilledButton.tonalIcon(
                            key: const Key('sshTofuConnect'),
                            onPressed: _connectWithTofu,
                            icon: const Icon(Icons.verified_user_outlined),
                            label: Text(l10n.tofuConnectAction),
                          ),
                        ],
                        if (conn.busy) ...[
                          const SizedBox(height: 10),
                          const LinearProgressIndicator(),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                explainStage(l10n, conn.statusStage),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            if (conn.latency != null)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  conn.latency!.reusedConnection
                                      ? '${l10n.pooledLabel} · ${l10n.latencyMs(conn.latency!.rttMs)}'
                                      : l10n.latencyMs(conn.latency!.rttMs),
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (conn.verifiedHost != null) ...[
                  const SizedBox(height: 18),
                  SettingsSectionGroup(
                    title: l10n.discoveredAgentsSection,
                    children: [
                      if (conn.candidates.isEmpty && !conn.busy)
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            l10n.noAgentsFoundHint,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        )
                      else
                        for (final agent in conn.candidates)
                          AgentCandidateRow(
                            agent: agent,
                            onTap: () {
                              widget.onOpenAgent(agent);
                              SettingsRouter.returnToChat(context);
                            },
                          ),
                      ListTile(
                        key: const Key('openAgentsBackendsFromHost'),
                        leading: Icon(Icons.tune_rounded, color: colors.primary),
                        title: Text(l10n.settingsManageAllBackends),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => SettingsRouter.pushPage(
                          context,
                          AgentsBackendsPage(
                            connection: conn,
                            chatRunning: widget.chatRunning,
                            onOpenAgent: widget.onOpenAgent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    l10n.privacyNotice,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? fieldId,
    bool secret = false,
    bool number = false,
    ValueChanged<String>? onChange,
  }) => TextField(
    key: fieldId == null ? null : ValueKey(fieldId),
    controller: controller,
    onChanged: onChange,
    enabled: !widget.chatRunning,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: !secret,
    keyboardType: number ? TextInputType.number : TextInputType.text,
    decoration: InputDecoration(labelText: label),
  );
}
