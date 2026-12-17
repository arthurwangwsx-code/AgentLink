import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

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
    if (data.length > sizeLimit) {
      final zh =
          View.of(context).platformDispatcher.locale.languageCode == 'zh';
      return SelectableText(
        data.substring(0, sizeLimit) +
            (zh
                ? '\n\n[长回复只显示前 64K 字符]'
                : '\n\n[Preview limited to 64K characters]'),
      );
    }
    if (streaming || !_markdown.hasMatch(data)) return SelectableText(data);
    return MarkdownBody(
      data: data,
      selectable: true,
      imageBuilder: (uri, title, alt) =>
          const Icon(Icons.image_not_supported_outlined, size: 18),
      onTapLink: (text, href, title) {},
    );
  }
}
