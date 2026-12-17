import 'package:flutter/material.dart';

import '../../../domain/stream_events.dart';
import '../../../l10n/app_localizations.dart';

/// Interactive Agent question prompt card supporting single-select, multi-select,
/// and custom freeform answers.
class QuestionCard extends StatefulWidget {
  final PendingQuestion question;
  final ValueChanged<List<String>> onSubmit;

  const QuestionCard({
    super.key,
    required this.question,
    required this.onSubmit,
  });

  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<QuestionCard> {
  final Set<String> _selected = {};
  final _other = TextEditingController();
  bool _showOther = false;

  @override
  void didUpdateWidget(covariant QuestionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.question.requestId != widget.question.requestId) {
      _selected.clear();
      _other.clear();
      _showOther = false;
    }
  }

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  void _submit() {
    final answers = <String>[..._selected];
    final custom = _other.text.trim();
    if (custom.isNotEmpty) answers.add(custom);
    if (answers.isEmpty) return;
    widget.onSubmit(answers);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final q = widget.question;
    final canSubmit = _selected.isNotEmpty || _other.text.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Card(
        key: const Key('questionCard'),
        margin: EdgeInsets.zero,
        color: colors.secondaryContainer.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.primary.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.help_outline_rounded,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.agentQuestionTitle,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(q.prompt, style: Theme.of(context).textTheme.bodyMedium),
              if (q.options.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final opt in q.options)
                      FilterChip(
                        selected: _selected.contains(opt.label),
                        label: Text(opt.label),
                        tooltip: opt.description,
                        onSelected: (picked) {
                          setState(() {
                            if (!q.multiSelect) _selected.clear();
                            if (picked) {
                              _selected.add(opt.label);
                            } else {
                              _selected.remove(opt.label);
                            }
                          });
                        },
                      ),
                    ActionChip(
                      label: Text(l10n.otherAnswerAction),
                      onPressed: () => setState(() => _showOther = !_showOther),
                    ),
                  ],
                ),
              ],
              if (_showOther || q.options.isEmpty) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const Key('questionCustomInput'),
                  controller: _other,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: l10n.typeAnswerHint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const Key('questionSubmitButton'),
                  onPressed: canSubmit ? _submit : null,
                  child: Text(l10n.submitAnswerAction),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact read-only receipt shown after the user answered an Agent question.
class AnsweredQuestionReceiptCard extends StatelessWidget {
  final AnsweredQuestionRecord record;

  const AnsweredQuestionReceiptCard({super.key, required this.record});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: 16,
            color: Colors.green.shade600,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${l10n.answeredReceiptPrefix}: ${record.answers.join(', ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
