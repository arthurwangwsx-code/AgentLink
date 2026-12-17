import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

/// Compact top search bar inside [ChatPage] for locating and stepping through
/// keyword matches within the current conversation.
class InChatSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final int matchCount;
  final int activeMatchIndex;
  final ValueChanged<String> onChanged;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onClose;

  const InChatSearchBar({
    super.key,
    required this.controller,
    required this.matchCount,
    required this.activeMatchIndex,
    required this.onChanged,
    required this.onPrevious,
    required this.onNext,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final hasQuery = controller.text.trim().isNotEmpty;
    return Container(
      key: const Key('inChatSearchBar'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const Key('inChatSearchInput'),
              controller: controller,
              autofocus: true,
              onChanged: onChanged,
              decoration: InputDecoration(
                isDense: true,
                hintText: l10n.inChatSearchHint,
                border: InputBorder.none,
              ),
            ),
          ),
          if (hasQuery)
            Text(
              matchCount == 0
                  ? '0/0'
                  : '${activeMatchIndex + 1}/$matchCount',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
            onPressed: matchCount > 0 ? onPrevious : null,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
            onPressed: matchCount > 0 ? onNext : null,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
