import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import 'settings_registry.dart';
import 'settings_router.dart';
import 'settings_widgets.dart';

class SettingsHomePage extends StatelessWidget {
  final SettingsDependencies deps;
  final SettingsRegistry registry;

  const SettingsHomePage({
    super.key,
    required this.deps,
    required this.registry,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        deps.connection,
        deps.connection.permissionPolicy,
        deps.chat,
        deps.localeController,
        deps.themeController,
        if (deps.workstationPrefs != null) deps.workstationPrefs!,
        if (deps.taskAlertPrefs != null) deps.taskAlertPrefs!,
      ]),
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final sections = <Widget>[];
        for (final section in registry.sections) {
          final visibleEntries = section.entries
              .where((e) => e.isVisible == null || e.isVisible!(deps))
              .toList();
          if (visibleEntries.isEmpty) continue;
          if (sections.isNotEmpty) sections.add(const SizedBox(height: 18));
          sections.add(
            SettingsSectionGroup(
              title: section.titleBuilder(l10n),
              children: [
                for (final entry in visibleEntries)
                  SettingsNavRow(
                    key: Key('settingsEntry_${entry.id}'),
                    icon: entry.icon,
                    iconColor: entry.iconColor,
                    title: entry.titleBuilder(l10n),
                    subtitle: entry.subtitleBuilder?.call(context, l10n, deps),
                    trailingBadge: entry.trailingBadgeBuilder?.call(
                      context,
                      deps,
                    ),
                    onTap: () => SettingsRouter.pushPage(
                      context,
                      entry.pageBuilder(context, deps),
                    ),
                  ),
              ],
            ),
          );
        }

        return SettingsPageScaffold(
          title: l10n.settingsTitle,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
            children: sections,
          ),
        );
      },
    );
  }
}
