import '../../../l10n/app_localizations.dart';
import '../../../state/interface_prefs_controller.dart';

String chatPermissionLabel(
  AppLocalizations l10n,
  ChatPermissionPreset preset,
) => switch (preset) {
  ChatPermissionPreset.readOnly => l10n.permReadOnlyTitle,
  ChatPermissionPreset.workspaceEdit => l10n.permWorkspaceTitle,
  ChatPermissionPreset.fullAccess => l10n.permFullAccessTitle,
};

String chatCollabModeLabel(AppLocalizations l10n, ChatCollabMode mode) =>
    switch (mode) {
      ChatCollabMode.standard => l10n.chatModeStandard,
      ChatCollabMode.plan => l10n.chatModePlan,
      ChatCollabMode.ask => l10n.chatModeAsk,
    };
