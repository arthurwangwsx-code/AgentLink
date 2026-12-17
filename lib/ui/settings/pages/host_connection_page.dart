import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../backends/remote_env_prefix.dart';
import '../../../domain/agent_profile.dart';
import '../../../domain/host_profile.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/connection_controller.dart';
import '../../../transport/ssh/key_generator.dart';
import '../../theme/app_theme.dart';
import '../settings_router.dart';
import '../settings_widgets.dart';
import 'agent_detail_config_page.dart';
import 'agents_backends_page.dart';
import 'custom_agents_page.dart';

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
  final _label = TextEditingController();
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _user = TextEditingController();
  final _pin = TextEditingController();
  final _password = TextEditingController();
  final _privateKey = TextEditingController();
  final _passphrase = TextEditingController();
  final _defaultCwd = TextEditingController();
  final _extraPath = TextEditingController();
  final _envVars = TextEditingController();
  final _altEndpoints = TextEditingController();

  SshAuthMethod _authMethod = SshAuthMethod.password;
  bool _rememberCredentials = false;
  bool _showAdvanced = false;

  @override
  void initState() {
    super.initState();
    final conn = widget.connection;
    final fallbackSaved = conn.lastHostKey != null
        ? conn.savedHosts[conn.lastHostKey]
        : (conn.savedHosts.isNotEmpty ? conn.savedHosts.values.first : null);
    final seed = widget.initialHost ?? conn.verifiedHost ?? fallbackSaved;
    if (seed != null) {
      _applyHostToFields(seed, clearSecret: false);
      final cached = conn.cachedCredentialFor(seed.hostKey);
      if (cached != null && cached.hasSecret) {
        _applyCredential(cached);
      } else if (widget.initialHost == null && conn.verifiedHost != null) {
        _applyCredential(conn.currentCredential);
      }
    }
  }

  void _applyCredential(AuthCredential cred) {
    _authMethod = cred.method;
    if (cred.method == SshAuthMethod.privateKey) {
      _privateKey.text = cred.privateKeyPem ?? '';
      _passphrase.text = cred.passphrase ?? '';
    } else {
      _password.text = cred.password ?? '';
    }
  }

  void _applyHostToFields(
    HostProfile target, {
    bool clearSecret = true,
    bool restoreCached = true,
  }) {
    _label.text = target.label;
    _host.text = target.host;
    _port.text = '${target.port}';
    _user.text = target.user;
    _pin.text = target.fingerprint;
    _authMethod = target.authMethod;
    _rememberCredentials = target.rememberCredentials;
    _defaultCwd.text = target.defaultCwd;
    _extraPath.text = target.extraPath;
    _envVars.text = formatEnvVarsBlock(target.envVars);
    _altEndpoints.text = target.alternateEndpoints
        .map((e) => '${e.host}:${e.port}')
        .join('\n');
    if (clearSecret) {
      _password.clear();
      _privateKey.clear();
      _passphrase.clear();
      final cached = widget.connection.cachedCredentialFor(target.hostKey);
      if (restoreCached && cached != null && cached.hasSecret) {
        _applyCredential(cached);
      }
    }
  }

  List<HostEndpoint> _parseAltEndpoints() {
    final out = <HostEndpoint>[];
    for (final line in _altEndpoints.text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final colon = trimmed.lastIndexOf(':');
      final epHost = colon > 0 ? trimmed.substring(0, colon).trim() : trimmed;
      final epPort = colon > 0
          ? (int.tryParse(trimmed.substring(colon + 1).trim()) ?? 22)
          : 22;
      final ep = HostEndpoint(host: epHost, port: epPort, label: 'Alt');
      if (ep.isValid) out.add(ep);
    }
    return out;
  }

  HostProfile get _target => HostProfile(
    _host.text.trim(),
    int.tryParse(_port.text.trim()) ?? 0,
    _user.text.trim(),
    _pin.text.trim(),
    TransportKind.ssh,
    _label.text.trim(),
    _authMethod,
    _rememberCredentials,
    _defaultCwd.text.trim(),
    _extraPath.text.trim(),
    parseEnvVarsBlock(_envVars.text),
    _parseAltEndpoints(),
  );

  AuthCredential get _credential => _authMethod == SshAuthMethod.privateKey
      ? AuthCredential.privateKey(
          _privateKey.text.trim(),
          passphrase: _passphrase.text.isEmpty ? null : _passphrase.text,
        )
      : AuthCredential.password(_password.text);

  void _onEndpointChanged({bool clearPin = false}) {
    if (clearPin) {
      _pin.clear();
      _password.clear();
      _privateKey.clear();
      _passphrase.clear();
      _rememberCredentials = false;
    }
    widget.connection.invalidateSession(clearHost: true);
    setState(() {});
  }

  Future<void> _importPrivateKeyFile() async {
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      final bytes = await files.first.xFile.readAsBytes();
      final pem = utf8.decode(bytes, allowMalformed: true).trim();
      if (pem.isNotEmpty && mounted) {
        setState(() => _privateKey.text = pem);
      }
    } catch (_) {}
  }

  Future<void> _generateEd25519Key() async {
    final l10n = AppLocalizations.of(context);
    final pair = await SshKeyGenerator.generateEd25519();
    if (!mounted) return;
    setState(() {
      _privateKey.text = pair.privateKeyOpenSshPem;
      _passphrase.clear();
    });
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.generatedPublicKeyTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.generatedPublicKeyHint),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(dialog).colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                pair.installOneLiner,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: pair.installOneLiner));
              Navigator.pop(dialog);
            },
            child: Text(l10n.copyCode),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(l10n.doneAction),
          ),
        ],
      ),
    );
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
          _privateKey.clear();
          _passphrase.clear();
        });
      }
    }
  }

  Future<void> _connectWithTofu() async {
    final l10n = AppLocalizations.of(context);
    final target = _target;
    final cred = _credential;
    if (!target.isValidEndpoint || !cred.hasSecret) return;

    // Never allow TOFU bypass if this host is already saved with a pinned key.
    final saved = widget.connection.savedHosts[target.hostKey];
    if (saved != null && saved.fingerprint.isNotEmpty) {
      setState(() => _pin.text = saved.fingerprint);
      await widget.connection.testAndDiscoverWithCredential(
        target.pinned(saved.fingerprint),
        cred,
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
                color: Theme.of(dialog).colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.5),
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
    await widget.connection.testAndDiscoverWithCredential(
      target.pinned(offered),
      cred,
    );
  }

  @override
  void dispose() {
    for (final c in [
      _label,
      _host,
      _port,
      _user,
      _pin,
      _password,
      _privateKey,
      _passphrase,
      _defaultCwd,
      _extraPath,
      _envVars,
      _altEndpoints,
    ]) {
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
        final hasSecret = _credential.hasSecret;
        final canTest =
            valid &&
            !conn.busy &&
            !widget.chatRunning &&
            _pin.text.trim().isNotEmpty &&
            hasSecret;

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
                          title: Text(host.displayLabel),
                          subtitle: Text(
                            '${host.user}@${host.host}:${host.port} · '
                            '${host.authMethod == SshAuthMethod.privateKey ? l10n.authMethodPrivateKey : l10n.authMethodPassword} · '
                            '${conn.hasSavedCredentialFor(host.hostKey) ? l10n.credentialSavedTag : l10n.credentialNotSavedTag}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (conn.hasSavedCredentialFor(host.hostKey) &&
                                  !conn.busy)
                                IconButton(
                                  key: Key('quickConnectHost_${host.hostKey}'),
                                  icon: Icon(
                                    Icons.bolt_rounded,
                                    color: colors.primary,
                                  ),
                                  tooltip: l10n.quickReconnectTooltip,
                                  onPressed: () {
                                    final cred = conn.cachedCredentialFor(
                                      host.hostKey,
                                    );
                                    if (cred == null || !cred.hasSecret) return;
                                    setState(() {
                                      _applyHostToFields(host);
                                      _applyCredential(cred);
                                    });
                                    conn.testAndDiscoverWithCredential(
                                      host,
                                      cred,
                                    );
                                  },
                                ),
                              IconButton(
                                key: Key('cloneHost_${host.hostKey}'),
                                icon: const Icon(
                                  Icons.content_copy_rounded,
                                  size: 19,
                                ),
                                tooltip: l10n.cloneHostTooltip,
                                onPressed: () {
                                  conn.invalidateSession(clearHost: true);
                                  setState(() {
                                    _applyHostToFields(
                                      host.withLabel(
                                        '${host.displayLabel} (${l10n.copySuffixLabel})',
                                      ),
                                      restoreCached: false,
                                    );
                                    _rememberCredentials = false;
                                  });
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: Text(l10n.hostClonedNotice),
                                      ),
                                    );
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.link_off_outlined),
                                tooltip: l10n.forgetHostTooltip,
                                onPressed: () => _confirmForgetHost(host),
                              ),
                            ],
                          ),
                          onTap: () {
                            conn.invalidateSession(clearHost: true);
                            setState(() => _applyHostToFields(host));
                          },
                        ),
                      SwitchListTile.adaptive(
                        dense: true,
                        title: Text(l10n.autoReconnectLastHostTitle),
                        subtitle: Text(l10n.autoReconnectLastHostDesc),
                        value: conn.autoReconnectLastHost,
                        onChanged: conn.setAutoReconnectLastHost,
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
                          _label,
                          l10n.hostDisplayNameOptional,
                          fieldId: 'hostLabel',
                          onChange: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 10),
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
                        SegmentedButton<SshAuthMethod>(
                          key: const Key('sshAuthMethodToggle'),
                          segments: [
                            ButtonSegment(
                              value: SshAuthMethod.password,
                              icon: const Icon(
                                Icons.password_rounded,
                                size: 16,
                              ),
                              label: Text(l10n.authMethodPassword),
                            ),
                            ButtonSegment(
                              value: SshAuthMethod.privateKey,
                              icon: const Icon(
                                Icons.vpn_key_outlined,
                                size: 16,
                              ),
                              label: Text(l10n.authMethodPrivateKey),
                            ),
                          ],
                          selected: {_authMethod},
                          onSelectionChanged: (set) => setState(() {
                            _authMethod = set.first;
                          }),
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
                        if (_authMethod == SshAuthMethod.password)
                          _field(
                            _password,
                            l10n.passwordLabel,
                            fieldId: 'password',
                            secret: true,
                            onChange: (_) => _onEndpointChanged(),
                          )
                        else ...[
                          TextField(
                            key: const Key('sshPrivateKey'),
                            controller: _privateKey,
                            enabled: !widget.chatRunning,
                            minLines: 3,
                            maxLines: 6,
                            autocorrect: false,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: l10n.privateKeyPemLabel,
                              hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                key: const Key('importPrivateKeyButton'),
                                onPressed: widget.chatRunning
                                    ? null
                                    : _importPrivateKeyFile,
                                icon: const Icon(
                                  Icons.upload_file_outlined,
                                  size: 18,
                                ),
                                label: Text(l10n.importKeyFileAction),
                              ),
                              OutlinedButton.icon(
                                key: const Key('generateEd25519KeyButton'),
                                onPressed: widget.chatRunning
                                    ? null
                                    : _generateEd25519Key,
                                icon: const Icon(Icons.key_rounded, size: 18),
                                label: Text(l10n.generateEd25519KeyAction),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _field(
                            _passphrase,
                            l10n.keyPassphraseOptionalLabel,
                            fieldId: 'passphrase',
                            secret: true,
                            onChange: (_) => setState(() {}),
                          ),
                        ],
                        const SizedBox(height: 6),
                        SwitchListTile.adaptive(
                          key: const Key('rememberCredentialsSwitch'),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(l10n.rememberCredentialsTitle),
                          subtitle: Text(l10n.rememberCredentialsDesc),
                          value: _rememberCredentials,
                          onChanged: widget.chatRunning
                              ? null
                              : (v) => setState(() => _rememberCredentials = v),
                        ),
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _showAdvanced = !_showAdvanced),
                          icon: Icon(
                            _showAdvanced
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                          ),
                          label: Text(l10n.advancedHostEnvTitle),
                        ),
                        if (_showAdvanced) ...[
                          _field(
                            _defaultCwd,
                            l10n.defaultWorkingDirOptional,
                            onChange: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 8),
                          _field(
                            _extraPath,
                            l10n.extraPathOptionalLabel,
                            onChange: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _envVars,
                            minLines: 2,
                            maxLines: 4,
                            autocorrect: false,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                            decoration: InputDecoration(
                              labelText: l10n.envVarsLabel,
                              hintText: 'NODE_ENV=development',
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _altEndpoints,
                            minLines: 2,
                            maxLines: 4,
                            autocorrect: false,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                            decoration: InputDecoration(
                              labelText: l10n.alternateEndpointsHint,
                              hintText: '192.168.1.10:22\n192.0.2.214:22',
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          key: const Key('sshTest'),
                          onPressed: canTest
                              ? () => conn.testAndDiscoverWithCredential(
                                  _target,
                                  _credential,
                                )
                              : null,
                          icon: const Icon(Icons.manage_search_rounded),
                          label: Text(l10n.testAndDiscoverAction),
                        ),
                        if (valid &&
                            !conn.busy &&
                            !widget.chatRunning &&
                            _pin.text.trim().isEmpty &&
                            hasSecret) ...[
                          const SizedBox(height: 8),
                          FilledButton.tonalIcon(
                            key: const Key('sshTofuConnect'),
                            onPressed: _connectWithTofu,
                            icon: const Icon(Icons.verified_user_outlined),
                            label: Text(l10n.tofuConnectAction),
                          ),
                        ],
                        if (conn.linkProgress.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _LinkProgressCard(steps: conn.linkProgress),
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
                            onClone: () => cloneAndCreateAgentFromProfile(
                              context,
                              connection: conn,
                              source: agent,
                              onOpenAgent: widget.onOpenAgent,
                            ),
                            onConfigure: () => SettingsRouter.pushPage(
                              context,
                              AgentDetailConfigPage(
                                connection: conn,
                                agent: agent,
                                onOpenAgent: widget.onOpenAgent,
                              ),
                            ),
                          ),
                      ListTile(
                        key: const Key('quickAddAgentOnHost'),
                        leading: Icon(
                          Icons.add_circle_outline_rounded,
                          color: colors.primary,
                        ),
                        title: Text(l10n.quickAddAgentOnHostAction),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () async {
                          final verified = conn.verifiedHost;
                          if (verified == null) return;
                          final res = await showCustomAgentEditorSheet(
                            context,
                            hostKey: verified.hostKey,
                            defaultCwd: verified.defaultCwd,
                          );
                          if (res == null) return;
                          await conn.saveCustomAgent(res.config);
                          if (res.connectImmediately &&
                              context.mounted &&
                              conn.verifiedHost?.poolKey == verified.poolKey) {
                            final profile = res.config.toAgentProfile(
                              fallbackCwd: verified.defaultCwd.isNotEmpty
                                  ? verified.defaultCwd
                                  : '/',
                            );
                            widget.onOpenAgent(profile);
                            SettingsRouter.returnToChat(context);
                          }
                        },
                      ),
                      ListTile(
                        key: const Key('openAgentsBackendsFromHost'),
                        leading: Icon(
                          Icons.tune_rounded,
                          color: colors.primary,
                        ),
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

class _LinkProgressCard extends StatelessWidget {
  final List<LinkProgressStep> steps;

  const _LinkProgressCard({required this.steps});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: const Key('linkProgressCard'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        children: [
          for (final step in steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  _stepIcon(step.status, colors),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _stepLabel(l10n, step.id),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: step.status == LinkStepStatus.running
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (step.elapsedMs != null)
                    Text(
                      '${step.elapsedMs}ms',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _stepIcon(LinkStepStatus status, ColorScheme colors) =>
      switch (status) {
        LinkStepStatus.ok => Icon(
          Icons.check_circle_rounded,
          size: 16,
          color: Colors.green.shade600,
        ),
        LinkStepStatus.running => const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        LinkStepStatus.failed => Icon(
          Icons.error_rounded,
          size: 16,
          color: colors.error,
        ),
        LinkStepStatus.pending => Icon(
          Icons.radio_button_unchecked_rounded,
          size: 16,
          color: colors.outline,
        ),
      };

  String _stepLabel(AppLocalizations l10n, String id) => switch (id) {
    'tcp' => l10n.linkStepTcp,
    'fingerprint' => l10n.linkStepFingerprint,
    'auth' => l10n.linkStepAuth,
    'discovery' => l10n.linkStepDiscovery,
    _ => id,
  };
}
