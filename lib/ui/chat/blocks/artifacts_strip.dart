import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/stream_events.dart';
import '../../../l10n/app_localizations.dart';
import 'diff_viewer_page.dart';

/// Compact horizontal strip summarizing files delivered or modified in a turn,
/// offering quick diff preview or path copy.
class ArtifactsStrip extends StatelessWidget {
  final List<FileDiffSummary> diffs;
  final ValueChanged<String>? onPreviewFile;

  const ArtifactsStrip({super.key, required this.diffs, this.onPreviewFile});

  @override
  Widget build(BuildContext context) {
    if (diffs.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: diffs.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final d = diffs[index];
            final baseName = d.path.contains('/')
                ? d.path.substring(d.path.lastIndexOf('/') + 1)
                : d.path;
            return GestureDetector(
              onLongPress: () {
                final preview = onPreviewFile;
                if (preview != null) {
                  preview(d.path);
                  return;
                }
                Clipboard.setData(ClipboardData(text: d.path));
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(l10n.copied)));
              },
              child: ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  d.isNew
                      ? Icons.note_add_outlined
                      : Icons.description_outlined,
                  size: 15,
                  color: colors.primary,
                ),
                label: Text(
                  '$baseName (+${d.addedLines}/-${d.removedLines})',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(fontFamily: 'monospace'),
                ),
                tooltip: d.path,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DiffViewerPage(diffs: [d]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
