import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import '../../l10n/app_localizations.dart';
import '../../state/interface_prefs_controller.dart';
import 'render/code_block.dart';
import 'render/stream_repair.dart';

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

typedef ReplyLinkHandler = Future<void> Function(
  BuildContext context,
  String label,
  String href,
  bool options,
);

class ReplyText extends StatefulWidget {
  final String data;
  final bool streaming;
  final bool renderStreamingMarkdown;
  final TableTint tableTint;
  final LinkOpenMode linkOpenMode;
  final ValueChanged<String>? onAskFixCode;
  final ReplyLinkHandler? onOpenLink;
  final int maxChars;

  const ReplyText(
    this.data, {
    super.key,
    this.streaming = false,
    this.renderStreamingMarkdown = false,
    this.tableTint = TableTint.follow,
    this.linkOpenMode = LinkOpenMode.inAppSheet,
    this.onAskFixCode,
    this.onOpenLink,
    this.maxChars = sizeLimit,
  });

  static final _markdown = RegExp(
    r'(^|\n)(#{1,6} |>|[-*] |[\x60~]{3}|\|)|\*\*|\x60|\[[^\]]+\]\(|https?://',
    caseSensitive: false,
  );
  static const sizeLimit = 64 * 1024;

  @override
  State<ReplyText> createState() => _ReplyTextState();
}

class _ReplyTextState extends State<ReplyText> {
  final _repairer = StreamingMarkdownRepair();

  @override
  void didUpdateWidget(covariant ReplyText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.streaming && oldWidget.streaming) {
      _repairer.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);
    final raw = widget.data;
    if (raw.length > widget.maxChars) {
      final zh =
          View.of(context).platformDispatcher.locale.languageCode == 'zh';
      final suffix =
          l10n?.longReplyPreviewNotice ??
          (zh
              ? '\n\n[长回复只显示前 64K 字符]'
              : '\n\n[Preview limited to 64K characters]');
      return SelectableText(raw.substring(0, widget.maxChars) + suffix);
    }

    if (widget.streaming && !widget.renderStreamingMarkdown) {
      return SelectableText(
        raw,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
      );
    }

    final displayData = widget.streaming ? _repairer.repair(raw) : raw;
    if (!ReplyText._markdown.hasMatch(displayData)) {
      return SelectableText(
        displayData,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
      );
    }

    final chunks = splitMarkdownChunks(displayData);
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
    final fills = tableTintFills(
      widget.tableTint,
      headerColor: colors.surfaceContainerHighest.withValues(alpha: 0.55),
      stripeColor: colors.onSurface.withValues(alpha: 0.045),
    );
    return MarkdownBody(
      data: chunk,
      selectable: true,
      builders: {
        if (widget.onOpenLink != null)
          'a': _ReplyLinkBuilder(onOpen: widget.onOpenLink!),
        'pre': _CodeBlockBuilder(l10n: l10n, onAskFixCode: widget.onAskFixCode),
      },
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
        tableBorder: TableBorder.all(
          color: colors.outlineVariant.withValues(alpha: 0.55),
          width: 0.8,
        ),
        tableCellsDecoration: BoxDecoration(
          color: fills.stripe ?? Colors.transparent,
        ),
        tableHead: Theme.of(context).textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w700,
          backgroundColor: widget.tableTint == TableTint.none
              ? Colors.transparent
              : fills.header,
        ),
      ),
      imageBuilder: (uri, title, alt) =>
          const Icon(Icons.image_not_supported_outlined, size: 18),
      onTapLink: (text, href, title) {
        if (href == null || href.trim().isEmpty) return;
        _showLinkSheet(context, l10n, text, href);
      },
    );
  }

  void _showLinkSheet(
    BuildContext context,
    AppLocalizations? l10n,
    String text,
    String href,
  ) {
    adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                text.isEmpty ? href : text,
                style: Theme.of(ctx).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              SelectableText(
                href,
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: Theme.of(ctx).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: href));
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n?.copied ?? 'Copied')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: Text(l10n?.copyCode ?? 'Copy'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReplyLinkBuilder extends MarkdownElementBuilder {
  _ReplyLinkBuilder({required this.onOpen});

  final ReplyLinkHandler onOpen;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final href = element.attributes['href'];
    if (href == null || href.trim().isEmpty) return null;
    final label = element.textContent;
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => onOpen(context, label, href, false),
        onLongPress: () => onOpen(context, label, href, true),
        child: Text(
          label.isEmpty ? href : label,
          style: (parentStyle ?? const TextStyle()).merge(preferredStyle),
        ),
      ),
    );
  }
}

class _CodeBlockBuilder extends MarkdownElementBuilder {
  final AppLocalizations? l10n;
  final ValueChanged<String>? onAskFixCode;

  _CodeBlockBuilder({required this.l10n, this.onAskFixCode});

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
    return SyntaxCodeBlockCard(
      language: language,
      code: codeText,
      copyLabel: l10n?.copyCode ?? 'Copy',
      copiedLabel: l10n?.copied ?? 'Copied',
      wrapLabel: l10n?.wrapCodeLabel ?? 'Wrap',
      previewLabel: l10n?.previewCodeAction ?? 'Preview',
      askFixLabel: l10n?.askAgentFixPreview ?? 'Ask Agent to adjust',
      onAskFix: onAskFixCode,
    );
  }
}
