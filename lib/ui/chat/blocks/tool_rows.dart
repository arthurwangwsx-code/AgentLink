import 'package:flutter/material.dart';

import '../../../domain/stream_events.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/interface_prefs_controller.dart';
import 'step_detail_page.dart';
import 'thinking_pill.dart';

class TurnProcessSection extends StatefulWidget {
  final String thinking;
  final List<ToolCallState> toolCalls;
  final bool streaming;
  final bool failed;
  final bool isLatestMessage;
  final StepDisplayMode displayMode;
  final StepCollapseTiming collapseTiming;

  const TurnProcessSection({
    super.key,
    required this.thinking,
    required this.toolCalls,
    this.streaming = false,
    this.failed = false,
    this.isLatestMessage = false,
    this.displayMode = StepDisplayMode.detailed,
    this.collapseTiming = StepCollapseTiming.afterTurn,
  });

  @override
  State<TurnProcessSection> createState() => _TurnProcessSectionState();
}

class _TurnProcessSectionState extends State<TurnProcessSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final hasThinking = widget.thinking.trim().isNotEmpty;
    final hasTools = widget.toolCalls.isNotEmpty;
    if (!hasThinking && !hasTools) return const SizedBox.shrink();

    // Streaming, failed, or latest turn under `onNextMessage` timing stay visible.
    final keepOpenForTiming =
        widget.isLatestMessage &&
        widget.collapseTiming == StepCollapseTiming.onNextMessage;
    if (widget.failed ||
        widget.toolCalls.any((e) => e.status == ToolCallStatus.failed) ||
        !widget.streaming && keepOpenForTiming) {
      return _buildExpandedBody(context);
    }

    final active = widget.toolCalls
        .where((t) => t.status == ToolCallStatus.running)
        .lastOrNull;
    final stepCount = (hasThinking ? 1 : 0) + widget.toolCalls.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const Key('turnProcessToggle'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    active == null
                        ? l10n.turnProcessSummary(stepCount)
                        : '${active.summary} · ${widget.toolCalls.where((t) => t.status == ToolCallStatus.completed).length}/${widget.toolCalls.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  _expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 6),
          _buildExpandedBody(context),
        ] else
          const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildExpandedBody(BuildContext context) {
    final compact = widget.displayMode == StepDisplayMode.compact;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact && widget.thinking.trim().isNotEmpty)
          ThinkingPill(streaming: widget.streaming),
        if (!widget.failed &&
            !widget.toolCalls.any((e) => e.status == ToolCallStatus.failed) &&
            widget.toolCalls.length >= (compact ? 1 : 3))
          ToolGroupRow(toolCalls: widget.toolCalls)
        else
          for (final call in widget.toolCalls) ToolRow(call: call),
      ],
    );
  }
}

class ToolGroupRow extends StatefulWidget {
  final List<ToolCallState> toolCalls;
  const ToolGroupRow({super.key, required this.toolCalls});

  @override
  State<ToolGroupRow> createState() => _ToolGroupRowState();
}

class _ToolGroupRowState extends State<ToolGroupRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final anyRunning = widget.toolCalls.any(
      (c) => c.status == ToolCallStatus.running,
    );

    return Container(
      key: const Key('toolGroupRow'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  if (anyRunning)
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: colors.primary,
                      ),
                    )
                  else
                    Icon(
                      Icons.build_outlined,
                      size: 15,
                      color: colors.onSurfaceVariant,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.toolGroupSummary(widget.toolCalls.length),
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Column(
                children: [
                  for (final call in widget.toolCalls) ToolRow(call: call),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class ToolRow extends StatefulWidget {
  final ToolCallState call;
  const ToolRow({super.key, required this.call});

  @override
  State<ToolRow> createState() => _ToolRowState();
}

class _ToolRowState extends State<ToolRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final call = widget.call;
    final hasOutput = call.output != null && call.output!.trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StepDetailPage(toolCall: call),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  _statusIcon(call.status, colors),
                  const SizedBox(width: 8),
                  Text(
                    call.verb,
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      call.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (call.addedLines != null || call.removedLines != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        '+${call.addedLines ?? 0} -${call.removedLines ?? 0}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontFamily: 'monospace',
                          color: colors.primary,
                        ),
                      ),
                    ),
                  if (hasOutput)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      icon: Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: () => setState(() => _expanded = !_expanded),
                    )
                  else
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
          if (_expanded && hasOutput)
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: SingleChildScrollView(
                child: SelectableText(
                  call.output!.trim(),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    height: 1.4,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusIcon(ToolCallStatus status, ColorScheme colors) =>
      switch (status) {
        ToolCallStatus.running => SizedBox(
          width: 13,
          height: 13,
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: colors.primary,
          ),
        ),
        ToolCallStatus.completed => Icon(
          Icons.check_circle_outline_rounded,
          size: 15,
          color: Colors.green.shade600,
        ),
        ToolCallStatus.failed => Icon(
          Icons.error_outline_rounded,
          size: 15,
          color: colors.error,
        ),
        ToolCallStatus.cancelled => Icon(
          Icons.cancel_outlined,
          size: 15,
          color: colors.onSurfaceVariant,
        ),
      };
}
