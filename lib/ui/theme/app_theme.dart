import 'package:flutter/material.dart';

import '../../domain/agent_profile.dart';
import '../../l10n/app_localizations.dart';

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF2B59FF),
      brightness: Brightness.light,
      surface: const Color(0xFFFAFAFC),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFFAFAFC),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFFAFAFC),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.45),
        thickness: 1,
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF8B9BFF),
      brightness: Brightness.dark,
      surface: const Color(0xFF11131B),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF11131B),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF11131B),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: const Color(0xFF1A1D28),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08), width: 0.7),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF1C1F2B),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF1A1D28),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: Colors.white.withValues(alpha: 0.1),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: Colors.white.withValues(alpha: 0.08),
        thickness: 0.8,
      ),
    );
  }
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
