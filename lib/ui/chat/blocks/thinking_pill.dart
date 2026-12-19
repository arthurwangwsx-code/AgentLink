import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

/// Only expose activity. Provider reasoning is not an execution trace.
class ThinkingPill extends StatelessWidget {
  final bool streaming;
  const ThinkingPill({super.key, required this.streaming});

  @override
  Widget build(BuildContext context) => Row(
    key: streaming ? const Key('thinkingLive') : null,
    children: [
      if (streaming)
        const SizedBox.square(
          dimension: 12,
          child: CircularProgressIndicator(strokeWidth: 1.8),
        )
      else
        const Icon(Icons.check_rounded, size: 16),
      const SizedBox(width: 8),
      Text(
        AppLocalizations.of(context).thinkingLabel,
        style: Theme.of(context).textTheme.labelMedium,
      ),
    ],
  );
}
