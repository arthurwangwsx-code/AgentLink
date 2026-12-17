import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/agent_profile.dart';
import '../../domain/host_profile.dart';
import '../../l10n/app_localizations.dart';
import '../../state/connection_controller.dart';
import '../../state/locale_controller.dart';
import '../theme/app_theme.dart';

class SettingsPage extends StatefulWidget {
  final ConnectionController connection;
  final LocaleController localeController;
  final bool chatRunning;
  final HostProfile? initialHost;
  final ValueChanged<AgentProfile> onOpenAgent;

  const SettingsPage({
    super.key,
    required this.connection,
    required this.localeController,
    required this.chatRunning,
    required this.onOpenAgent,
    this.initialHost,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _user = TextEditingController();
  final _pin = TextEditingController();
  final _password = TextEditingController();
  final _exe = TextEditingController();
  final _cwd = TextEditingController();

  bool _manualExpanded = false;
  BackendProtocol _manualProtocol = BackendProtocol.acp;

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

  void _openManualAgent() {
    final l10n = AppLocalizations.of(context);
    final agent = AgentProfile(
      l10n.customBackendTitle,
      _exe.text.trim(),
      _cwd.text.trim(),
      _manualProtocol.defaultArgs,
      _manualProtocol,
    );
    try {
      agent.validatePaths();
    } catch (_) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.stageInvalidAgent)));
      return;
    }
    widget.onOpenAgent(agent);
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _user, _pin, _password, _exe, _cwd]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.connection, widget.localeController]),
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
          appBar: AppBar(title: Text(l10n.settingsTitle)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (conn.savedHosts.isNotEmpty) ...[
                  _SectionHeader(title: l10n.savedHostsSection),
                  for (final host in conn.savedHosts.values)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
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
                    ),
                  const SizedBox(height: 12),
                ],
                _SectionHeader(title: l10n.configureHostSection),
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
                  _SectionHeader(title: l10n.discoveredAgentsSection),
                  if (conn.candidates.isEmpty && !conn.busy)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        l10n.noAgentsFoundHint,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  for (final agent in conn.candidates)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(
                          _iconForProtocol(agent.protocol),
                          color: colors.primary,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                agent.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.secondaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                protocolDisplayName(l10n, agent.protocol),
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: colors.onSecondaryContainer,
                                    ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          agent.executable,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          widget.onOpenAgent(agent);
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('manualBackendToggle'),
                      onPressed: () =>
                          setState(() => _manualExpanded = !_manualExpanded),
                      icon: Icon(
                        _manualExpanded
                            ? Icons.expand_less_rounded
                            : Icons.tune_rounded,
                      ),
                      label: Text(l10n.manualBackendToggle),
                    ),
                  ),
                  if (_manualExpanded)
                    Card(
                      margin: const EdgeInsets.only(top: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              l10n.protocolLabel,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            const SizedBox(height: 8),
                            SegmentedButton<BackendProtocol>(
                              segments: [
                                ButtonSegment(
                                  value: BackendProtocol.acp,
                                  label: Text(l10n.protocolAcp),
                                ),
                                ButtonSegment(
                                  value: BackendProtocol.codexJsonl,
                                  label: Text(l10n.protocolCodex),
                                ),
                                ButtonSegment(
                                  value: BackendProtocol.claudeStreamJson,
                                  label: Text(l10n.protocolClaude),
                                ),
                              ],
                              selected: {_manualProtocol},
                              onSelectionChanged: (set) =>
                                  setState(() => _manualProtocol = set.first),
                            ),
                            const SizedBox(height: 10),
                            _field(_exe, l10n.executablePathLabel),
                            const SizedBox(height: 10),
                            _field(_cwd, l10n.workingDirLabel),
                            const SizedBox(height: 10),
                            FilledButton.tonal(
                              onPressed: _openManualAgent,
                              child: Text(l10n.openChatAction),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 18),
                _SectionHeader(title: l10n.appearanceAndLanguageSection),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: SegmentedButton<String>(
                      key: const Key('languageSelector'),
                      segments: [
                        ButtonSegment(
                          value: 'system',
                          label: Text(l10n.languageSystem),
                        ),
                        ButtonSegment(
                          value: 'zh',
                          label: Text(l10n.languageChinese),
                        ),
                        ButtonSegment(
                          value: 'en',
                          label: Text(l10n.languageEnglish),
                        ),
                      ],
                      selected: {widget.localeController.selectionCode},
                      onSelectionChanged: (selected) {
                        widget.localeController.setLocaleCode(selected.first);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  l10n.privacyNotice,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  IconData _iconForProtocol(BackendProtocol protocol) => switch (protocol) {
    BackendProtocol.acp => Icons.auto_awesome_rounded,
    BackendProtocol.codexJsonl => Icons.terminal_rounded,
    BackendProtocol.claudeStreamJson => Icons.psychology_outlined,
  };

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

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
