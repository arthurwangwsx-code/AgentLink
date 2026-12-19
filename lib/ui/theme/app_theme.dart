import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';

import '../../domain/agent_profile.dart';
import '../../l10n/app_localizations.dart';

class AppTheme {
  static ThemeData light() => const UiTokens().theme(Brightness.light);
  static ThemeData dark() => const UiTokens().theme(Brightness.dark);
}

String explainStage(AppLocalizations l10n, String stage) => switch (stage) {
  'offline' => l10n.stageOffline,
  'fingerprint' => l10n.stageFingerprint,
  'network' => l10n.stageNetwork,
  'handshake' => l10n.stageHandshake,
  'unverified' => l10n.stageUnverified,
  'mismatch' => l10n.stageMismatch,
  'authentication' => l10n.stageAuthentication,
  'privateKeyInvalid' => l10n.stagePrivateKeyInvalid,
  'ssh' => l10n.stageSsh,
  'discovering' => l10n.stageDiscovering,
  'discovery' => l10n.stageDiscovery,
  'agentConnecting' => l10n.stageAgentConnecting,
  'agent' => l10n.stageAgent,
  'persistentConfig' => l10n.persistentConfigError,
  'persistentScope' => l10n.persistentScopeError,
  'persistentUnavailable' => l10n.persistentUnavailable,
  'invalidAgent' => l10n.stageInvalidAgent,
  'online' => l10n.stageOnline,
  'reconnecting' => l10n.stageReconnecting,
  'stopped' => l10n.stageStopped,
  'unconfirmed' => l10n.stageUnconfirmed,
  'fileUpload' => l10n.stageFileUpload,
  _ => l10n.stageDefault,
};

String protocolDisplayName(AppLocalizations l10n, BackendProtocol protocol) =>
    switch (protocol) {
      BackendProtocol.acp => l10n.protocolAcp,
      BackendProtocol.codexJsonl => l10n.protocolCodex,
      BackendProtocol.claudeStreamJson => l10n.protocolClaude,
    };
