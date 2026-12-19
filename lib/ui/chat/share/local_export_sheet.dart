import 'package:adaptive_ui/surfaces.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../domain/chat_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../storage/redactor.dart';

enum ExportScope { singleMessage, fullConversation }

/// Builds a redacted Markdown transcript for the selected messages.
String buildRedactedMarkdownExport({
  required String title,
  required List<ChatMessage> messages,
  bool includeThinking = true,
  bool includeTools = true,
}) {
  final buf = StringBuffer();
  buf.writeln('# ${SecretRedactor.redact(title)}');
  buf.writeln();
  for (final msg in messages) {
    buf.writeln(msg.isUser ? '## User' : '## Assistant');
    buf.writeln();
    if (!msg.isUser && includeThinking && msg.thinking.trim().isNotEmpty) {
      buf.writeln('<details><summary>Thinking</summary>');
      buf.writeln();
      buf.writeln(SecretRedactor.redact(msg.thinking.trim()));
      buf.writeln();
      buf.writeln('</details>');
      buf.writeln();
    }
    if (!msg.isUser && includeTools && msg.toolCalls.isNotEmpty) {
      buf.writeln('**Tools:**');
      for (final tool in msg.toolCalls) {
        buf.writeln(
          '- `${SecretRedactor.redact(tool.verb)}` (${tool.status.name})${tool.summary.isNotEmpty ? ': ${SecretRedactor.redact(tool.summary)}' : ''}',
        );
      }
      buf.writeln();
    }
    buf.writeln(SecretRedactor.redact(msg.body));
    buf.writeln();
  }
  return buf.toString();
}

/// Builds a standalone offline HTML document with automatic secret redaction.
String buildRedactedHtmlExport({
  required String title,
  required List<ChatMessage> messages,
  bool includeThinking = true,
  bool includeTools = true,
}) {
  const esc = HtmlEscape();
  final safeTitle = esc.convert(SecretRedactor.redact(title));
  final buf = StringBuffer()
    ..writeln('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">')
    ..writeln(
      '<meta name="viewport" content="width=device-width,initial-scale=1">',
    )
    ..writeln('<title>$safeTitle</title>')
    ..writeln(
      '<style>body{font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;max-width:780px;margin:24px auto;padding:0 16px;line-height:1.6;color:#1f2328;background:#fafafa}'
      '.msg{padding:14px 16px;border-radius:12px;margin:12px 0;white-space:pre-wrap;word-break:break-word}'
      '.user{background:#e8f0fe;border:1px solid #d2e3fc}'
      '.assistant{background:#ffffff;border:1px solid #e5e7eb}'
      '.role{font-size:12px;font-weight:700;opacity:.65;margin-bottom:6px;text-transform:uppercase}'
      'details{margin:6px 0;padding:8px 10px;background:#f3f4f6;border-radius:8px;font-size:13px}'
      '.tools{font-size:12px;color:#4b5563;margin-bottom:8px}</style></head><body>',
    )
    ..writeln('<h1>$safeTitle</h1>');

  for (final msg in messages) {
    final cls = msg.isUser ? 'user' : 'assistant';
    final role = msg.isUser ? 'User' : 'Assistant';
    buf.writeln('<div class="msg $cls"><div class="role">$role</div>');
    if (!msg.isUser && includeThinking && msg.thinking.trim().isNotEmpty) {
      buf.writeln(
        '<details><summary>Thinking</summary>${esc.convert(SecretRedactor.redact(msg.thinking.trim()))}</details>',
      );
    }
    if (!msg.isUser && includeTools && msg.toolCalls.isNotEmpty) {
      buf.write('<div class="tools">');
      for (final tool in msg.toolCalls) {
        buf.write(
          '<div>• ${esc.convert(SecretRedactor.redact(tool.verb))} (${tool.status.name})</div>',
        );
      }
      buf.writeln('</div>');
    }
    buf.writeln(esc.convert(SecretRedactor.redact(msg.body)));
    buf.writeln('</div>');
  }
  buf.writeln('</body></html>');
  return buf.toString();
}

Future<void> showLocalExportSheet(
  BuildContext context, {
  required ConversationRecord conversation,
  ChatMessage? singleMessage,
}) {
  return adaptiveSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _LocalExportSheet(
      conversation: conversation,
      singleMessage: singleMessage,
    ),
  );
}

class _LocalExportSheet extends StatefulWidget {
  final ConversationRecord conversation;
  final ChatMessage? singleMessage;

  const _LocalExportSheet({
    required this.conversation,
    this.singleMessage,
  });

  @override
  State<_LocalExportSheet> createState() => _LocalExportSheetState();
}

class _LocalExportSheetState extends State<_LocalExportSheet> {
  final _cardKey = GlobalKey();
  late ExportScope _scope;
  bool _includeThinking = true;
  bool _includeTools = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _scope = widget.singleMessage != null
        ? ExportScope.singleMessage
        : ExportScope.fullConversation;
  }

  List<ChatMessage> get _selectedMessages =>
      _scope == ExportScope.singleMessage && widget.singleMessage != null
          ? [widget.singleMessage!]
          : widget.conversation.entries;

  Future<void> _shareMarkdown() async {
    setState(() => _exporting = true);
    try {
      final md = buildRedactedMarkdownExport(
        title: widget.conversation.title,
        messages: _selectedMessages,
        includeThinking: _includeThinking,
        includeTools: _includeTools,
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/agent-chat-${DateTime.now().millisecondsSinceEpoch}.md',
      );
      await file.writeAsString(md);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/markdown')],
          title: widget.conversation.title,
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _shareHtml() async {
    setState(() => _exporting = true);
    try {
      final html = buildRedactedHtmlExport(
        title: widget.conversation.title,
        messages: _selectedMessages,
        includeThinking: _includeThinking,
        includeTools: _includeTools,
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/agent-chat-${DateTime.now().millisecondsSinceEpoch}.html',
      );
      await file.writeAsString(html);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'text/html')],
          title: widget.conversation.title,
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _sharePngCard() async {
    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/agent-chat-card-${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          title: widget.conversation.title,
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final previewMsgs = _selectedMessages.take(8).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.exportAndShareTitle,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.exportRedactionNotice,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (widget.singleMessage != null)
              SegmentedButton<ExportScope>(
                segments: [
                  ButtonSegment(
                    value: ExportScope.singleMessage,
                    label: Text(l10n.exportScopeSingle),
                  ),
                  ButtonSegment(
                    value: ExportScope.fullConversation,
                    label: Text(l10n.exportScopeConversation),
                  ),
                ],
                selected: {_scope},
                onSelectionChanged: (set) =>
                    setState(() => _scope = set.first),
              ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.includeThinkingLabel),
              value: _includeThinking,
              onChanged: (v) => setState(() => _includeThinking = v),
            ),
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.includeToolsLabel),
              value: _includeTools,
              onChanged: (v) => setState(() => _includeTools = v),
            ),
            const SizedBox(height: 8),
            // Card preview captured for PNG export
            RepaintBoundary(
              key: _cardKey,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      SecretRedactor.redact(widget.conversation.title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final msg in previewMsgs) ...[
                      Text(
                        msg.isUser ? 'USER' : 'ASSISTANT',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        SecretRedactor.redact(msg.body),
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_selectedMessages.length > previewMsgs.length)
                      Text(
                        '+${_selectedMessages.length - previewMsgs.length} more messages (full text in Markdown/HTML)',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _exporting ? null : _shareMarkdown,
                    icon: const Icon(Icons.description_outlined, size: 18),
                    label: const Text('Markdown'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _exporting ? null : _shareHtml,
                    icon: const Icon(Icons.public_rounded, size: 18),
                    label: const Text('HTML'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _exporting ? null : _sharePngCard,
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: const Text('PNG'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
