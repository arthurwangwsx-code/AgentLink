import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../l10n/app_localizations.dart';

/// Splits long Markdown into ~2000-char chunks at paragraph boundaries outside
/// fenced code blocks so streaming / long replies isolate repaints cleanly.
List<String> splitMarkdownChunks(String source, {int targetChars = 2000}) {
  if (source.length <= targetChars) return [source];
  final lines = source.split('\n');
  final chunks = <String>[];
  final current = StringBuffer();
  var inFence = false;

  for (final line in lines) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      inFence = !inFence;
    }
    if (current.isNotEmpty) current.write('\n');
    current.write(line);

    if (!inFence && trimmed.isEmpty && current.length >= targetChars) {
      chunks.add(current.toString().trimRight());
      current.clear();
    }
  }
  if (current.isNotEmpty) {
    chunks.add(current.toString());
  }
  return chunks.isEmpty ? [source] : chunks;
}

class ReplyText extends StatelessWidget {
  final String data;
  final bool streaming;

  const ReplyText(this.data, {super.key, this.streaming = false});

  static final _markdown = RegExp(
    r'(^|\n)(#{1,6} |>|[-*] |[\x60~]{3}|\|)|\*\*|\x60|\[[^\]]+\]\(',
  );
  static const sizeLimit = 64 * 1024;

  @override
  Widget build(BuildContext context) {
    final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);
    if (data.length > sizeLimit) {
      final zh =
          View.of(context).platformDispatcher.locale.languageCode == 'zh';
      final suffix =
          l10n?.longReplyPreviewNotice ??
          (zh
              ? '\n\n[长回复只显示前 64K 字符]'
              : '\n\n[Preview limited to 64K characters]');
      return SelectableText(data.substring(0, sizeLimit) + suffix);
    }
    if (streaming || !_markdown.hasMatch(data)) {
      return SelectableText(
        data,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
      );
    }

    final chunks = splitMarkdownChunks(data);
    final colors = Theme.of(context).colorScheme;
    if (chunks.length == 1) {
      return _buildMarkdownChunk(context, chunks.first, l10n, colors);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < chunks.length; i++)
          RepaintBoundary(
            key: ValueKey('md-chunk-$i'),
            child: Padding(
              padding: EdgeInsets.only(bottom: i < chunks.length - 1 ? 8 : 0),
              child: _buildMarkdownChunk(context, chunks[i], l10n, colors),
            ),
          ),
      ],
    );
  }

  Widget _buildMarkdownChunk(
    BuildContext context,
    String chunk,
    AppLocalizations? l10n,
    ColorScheme colors,
  ) {
    return MarkdownBody(
      data: chunk,
      selectable: true,
      builders: {'pre': _CodeBlockBuilder(l10n: l10n, colors: colors)},
      styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
        p: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.55),
        code: TextStyle(
          fontFamily: 'monospace',
          fontSize: 13,
          backgroundColor: colors.surfaceContainerHighest.withValues(
            alpha: 0.55,
          ),
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: colors.primary, width: 3)),
          color: colors.surfaceContainerLow,
        ),
      ),
      imageBuilder: (uri, title, alt) =>
          const Icon(Icons.image_not_supported_outlined, size: 18),
      onTapLink: (text, href, title) {},
    );
  }
}

class _CodeBlockBuilder extends MarkdownElementBuilder {
  final AppLocalizations? l10n;
  final ColorScheme colors;

  _CodeBlockBuilder({required this.l10n, required this.colors});

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    var language = '';
    final children = element.children;
    if (children != null && children.isNotEmpty) {
      final first = children.first;
      if (first is md.Element && first.tag == 'code') {
        final cls = first.attributes['class'] ?? '';
        if (cls.startsWith('language-')) {
          language = cls.substring('language-'.length);
        }
      }
    }
    final codeText = element.textContent.trimRight();
    return _CopyableCodeCard(
      language: language,
      code: codeText,
      copyLabel: l10n?.copyCode ?? 'Copy',
      copiedLabel: l10n?.copied ?? 'Copied',
      colors: colors,
    );
  }
}

class _CopyableCodeCard extends StatefulWidget {
  final String language;
  final String code;
  final String copyLabel;
  final String copiedLabel;
  final ColorScheme colors;

  const _CopyableCodeCard({
    required this.language,
    required this.code,
    required this.copyLabel,
    required this.copiedLabel,
    required this.colors,
  });

  @override
  State<_CopyableCodeCard> createState() => _CopyableCodeCardState();
}

class _CopyableCodeCardState extends State<_CopyableCodeCard> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.colors.surfaceContainerHighest.withValues(alpha: 0.45);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: widget.colors.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: Row(
              children: [
                Text(
                  widget.language.isEmpty ? 'code' : widget.language,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: widget.colors.onSurfaceVariant,
                    fontFamily: 'monospace',
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _copy,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 28),
                  ),
                  icon: Icon(
                    _copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 14,
                  ),
                  label: Text(
                    _copied ? widget.copiedLabel : widget.copyLabel,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: SelectableText(
              widget.code,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
