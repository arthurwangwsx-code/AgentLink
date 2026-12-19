import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import 'content_preview.dart';

class PdfPreview extends StatefulWidget {
  const PdfPreview({super.key, required this.path, required this.title});

  final String path;
  final String title;

  @override
  State<PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState extends State<PdfPreview> {
  int _page = 0;
  int _count = 0;
  Uint8List? _bytes;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _render(0);
  }

  Future<void> _render(int page) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await previewPlatform.invokeMapMethod<String, Object>(
        'renderPdfPage',
        {'path': widget.path, 'page': page},
      );
      if (result == null) throw StateError('PDF unavailable');
      if (mounted) {
        setState(() {
          _page = page;
          _count = result['count'] as int;
          _bytes = result['image'] as Uint8List;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final bytes = _bytes;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: Center(
          child: _failed
              ? Text(loc.previewFileViewerUnavailable)
              : _loading || bytes == null
              ? const CircularProgressIndicator()
              : InteractiveViewer(
                  key: ValueKey(_page),
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
        ),
        bottomNavigationBar: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: MaterialLocalizations.of(context).previousPageTooltip,
                onPressed: !_loading && _page > 0
                    ? () => _render(_page - 1)
                    : null,
                icon: const Icon(Icons.navigate_before),
              ),
              if (_count > 0) Text('${_page + 1} / $_count'),
              IconButton(
                tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                onPressed: !_loading && _page + 1 < _count
                    ? () => _render(_page + 1)
                    : null,
                icon: const Icon(Icons.navigate_next),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
