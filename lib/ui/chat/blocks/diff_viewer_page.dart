import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/stream_events.dart';
import '../../../l10n/app_localizations.dart';

class ChangeCard extends StatelessWidget {
  final List<FileDiffSummary> diffs;

  const ChangeCard({super.key, required this.diffs});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    if (diffs.isEmpty) return const SizedBox.shrink();
    final preview = diffs.take(3).toList();
    return Card(
      key: const Key('changeCard'),
      margin: const EdgeInsets.only(top: 10, bottom: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => DiffViewerPage(diffs: diffs)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.difference_outlined, size: 17, color: colors.primary),
                  const SizedBox(width: 6),
                  Text(
                    l10n.changesSummaryTitle(diffs.length),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    l10n.viewDiffAction,
                    style: Theme.of(
                      context,
                    ).textTheme.labelMedium?.copyWith(color: colors.primary),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: colors.primary,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              for (final f in preview)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          f.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Text(
                        '+${f.addedLines}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: Colors.green.shade700,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '-${f.removedLines}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: colors.error,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class DiffViewerPage extends StatefulWidget {
  final List<FileDiffSummary> diffs;

  const DiffViewerPage({super.key, required this.diffs});

  @override
  State<DiffViewerPage> createState() => _DiffViewerPageState();
}

class _DiffViewerPageState extends State<DiffViewerPage> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final active = widget.diffs[_index];
    final lines = active.unifiedDiff.split('\n');

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.diffViewerTitle),
        actions: [
          IconButton(
            tooltip: l10n.copyPatchAction,
            icon: const Icon(Icons.copy_rounded, size: 20),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: active.unifiedDiff));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(l10n.copied)));
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.diffs.length > 1)
              SizedBox(
                height: 46,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  itemCount: widget.diffs.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => ChoiceChip(
                    selected: i == _index,
                    label: Text(
                      widget.diffs[i].path.split('/').last,
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                    onSelected: (_) => setState(() => _index = i),
                  ),
                ),
              ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: lines.length,
                itemBuilder: (context, i) {
                  final line = lines[i];
                  Color? bg;
                  Color? fg;
                  if (line.startsWith('+') && !line.startsWith('+++')) {
                    bg = Colors.green.withValues(alpha: 0.14);
                    fg = Colors.green.shade800;
                  } else if (line.startsWith('-') && !line.startsWith('---')) {
                    bg = colors.error.withValues(alpha: 0.14);
                    fg = colors.error;
                  } else if (line.startsWith('@@')) {
                    bg = colors.primaryContainer.withValues(alpha: 0.35);
                    fg = colors.primary;
                  }
                  return Container(
                    color: bg,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 1.5,
                    ),
                    child: SelectableText(
                      line,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        color: fg,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
