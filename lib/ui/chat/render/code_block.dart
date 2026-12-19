import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/github.dart';

/// Shared Highlight singleton initialized lazily with built-in language modes.
final Highlight _sharedHighlight = Highlight()
  ..registerLanguages(builtinAllLanguages);

String _normalizeLanguage(String raw) {
  final lower = raw.trim().toLowerCase();
  return switch (lower) {
    'ts' || 'tsx' => 'typescript',
    'js' || 'jsx' || 'mjs' || 'cjs' => 'javascript',
    'py' => 'python',
    'sh' || 'zsh' || 'shell' => 'bash',
    'yml' => 'yaml',
    'md' => 'markdown',
    'rs' => 'rust',
    'kt' => 'kotlin',
    'rb' => 'ruby',
    'c++' || 'cc' || 'cxx' || 'hpp' => 'cpp',
    'cs' => 'csharp',
    'patch' => 'diff',
    _ => lower,
  };
}

/// Syntax-highlighted fenced code block card with language header, 1-tap copy,
/// and horizontal-scroll / soft-wrap toggle.
class SyntaxCodeBlockCard extends StatefulWidget {
  final String language;
  final String code;
  final String copyLabel;
  final String copiedLabel;
  final String wrapLabel;
  final String previewLabel;
  final String askFixLabel;
  final ValueChanged<String>? onAskFix;

  const SyntaxCodeBlockCard({
    super.key,
    required this.language,
    required this.code,
    required this.copyLabel,
    required this.copiedLabel,
    this.wrapLabel = 'Wrap',
    this.previewLabel = 'Preview',
    this.askFixLabel = 'Ask Agent to adjust',
    this.onAskFix,
  });

  @override
  State<SyntaxCodeBlockCard> createState() => _SyntaxCodeBlockCardState();
}

class _SyntaxCodeBlockCardState extends State<SyntaxCodeBlockCard> {
  bool _copied = false;
  bool _wrapLines = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  TextSpan _buildHighlightedSpan(BuildContext context, bool isDark) {
    const baseStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13,
      height: 1.45,
    );
    final colors = Theme.of(context).colorScheme;
    final defaultStyle = baseStyle.copyWith(color: colors.onSurface);

    // Avoid highlighting very large blobs synchronously on the UI thread.
    if (widget.code.isEmpty || widget.code.length > 24 * 1024) {
      return TextSpan(text: widget.code, style: defaultStyle);
    }
    final lang = _normalizeLanguage(widget.language);
    if (lang.isEmpty) {
      return TextSpan(text: widget.code, style: defaultStyle);
    }
    try {
      final result = _sharedHighlight.highlight(
        code: widget.code,
        language: lang,
      );
      final renderer = TextSpanRenderer(
        defaultStyle,
        isDark ? atomOneDarkTheme : githubTheme,
      );
      result.render(renderer);
      return renderer.span ?? TextSpan(text: widget.code, style: defaultStyle);
    } catch (_) {
      return TextSpan(text: widget.code, style: defaultStyle);
    }
  }

  bool get _isPreviewableMarkup {
    final lang = widget.language.trim().toLowerCase();
    return (lang == 'html' || lang == 'svg') && widget.code.trim().isNotEmpty;
  }

  void _openOfflinePreview() {
    adaptiveSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${widget.language.toUpperCase()} · ${widget.previewLabel}',
                      style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.onAskFix != null)
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        widget.onAskFix!(widget.code);
                      },
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                      label: Text(widget.askFixLabel),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Theme.of(
                        ctx,
                      ).colorScheme.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      widget.code,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = colors.surfaceContainerHighest.withValues(alpha: 0.45);
    final span = _buildHighlightedSpan(context, isDark);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: Row(
              children: [
                Text(
                  widget.language.isEmpty ? 'code' : widget.language,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (_isPreviewableMarkup)
                  TextButton.icon(
                    onPressed: _openOfflinePreview,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                    ),
                    icon: const Icon(Icons.preview_outlined, size: 14),
                    label: Text(
                      widget.previewLabel,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => setState(() => _wrapLines = !_wrapLines),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                  ),
                  icon: Icon(
                    _wrapLines
                        ? Icons.wrap_text_rounded
                        : Icons.notes_rounded,
                    size: 14,
                    color: _wrapLines ? colors.primary : colors.onSurfaceVariant,
                  ),
                  label: Text(
                    widget.wrapLabel,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: _wrapLines
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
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
          if (_wrapLines)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText.rich(span),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: SelectableText.rich(span),
            ),
        ],
      ),
    );
  }
}
