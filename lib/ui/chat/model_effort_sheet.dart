import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../state/connection_controller.dart';

Future<void> showModelEffortSheet(
  BuildContext context, {
  required ConnectionController connection,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ModelEffortSheetBody(connection: connection),
  );
}

class _ModelEffortSheetBody extends StatefulWidget {
  final ConnectionController connection;
  const _ModelEffortSheetBody({required this.connection});

  @override
  State<_ModelEffortSheetBody> createState() => _ModelEffortSheetBodyState();
}

class _ModelEffortSheetBodyState extends State<_ModelEffortSheetBody> {
  bool _saveAsDefault = false;
  bool _switching = false;

  Future<void> _pickModel(String id) async {
    setState(() => _switching = true);
    try {
      await widget.connection.setModel(id, saveAsDefault: _saveAsDefault);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _pickEffort(String id) async {
    setState(() => _switching = true);
    try {
      await widget.connection.setEffort(id, saveAsDefault: _saveAsDefault);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _pickMode(String id) async {
    setState(() => _switching = true);
    try {
      await widget.connection.setMode(id, saveAsDefault: _saveAsDefault);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.connection,
      builder: (context, _) {
        final caps = widget.connection.currentCapabilities;
        final efforts = caps.activeEfforts;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      l10n.modelSheetTitle,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (_switching)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.modelSectionTitle,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                if (caps.models.isEmpty)
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        l10n.noDynamicModelsHint,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final model in caps.models)
                        ChoiceChip(
                          key: Key('modelOption_${model.id}'),
                          selected: caps.currentModelId == model.id,
                          label: Text(model.label),
                          onSelected: _switching
                              ? null
                              : (_) => _pickModel(model.id),
                        ),
                    ],
                  ),
                const SizedBox(height: 16),
                Text(
                  l10n.reasoningEffortSectionTitle,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                if (efforts.isEmpty)
                  Text(
                    l10n.effortNotSupportedHint,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final effort in efforts)
                        ChoiceChip(
                          key: Key('effortOption_${effort.id}'),
                          selected: caps.currentEffortId == effort.id,
                          label: Text(effort.label),
                          onSelected: _switching
                              ? null
                              : (_) => _pickEffort(effort.id),
                        ),
                    ],
                  ),
                if (caps.modes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    l10n.permissionModeSectionTitle,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mode in caps.modes)
                        ChoiceChip(
                          key: Key('modeOption_${mode.id}'),
                          selected: caps.currentModeId == mode.id,
                          avatar: mode.isRisky
                              ? Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: colors.error,
                                )
                              : null,
                          label: Text(mode.label),
                          onSelected: _switching
                              ? null
                              : (_) => _pickMode(mode.id),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    l10n.saveAsBackendDefault,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  value: _saveAsDefault,
                  onChanged: (v) => setState(() => _saveAsDefault = v),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
