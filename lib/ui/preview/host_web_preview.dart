import 'dart:async';

import 'package:flutter/material.dart';

import '../../domain/content_reference.dart';
import '../../l10n/app_localizations.dart';
import '../../remote/preview_file_reader.dart';
import '../../state/content_preview_source.dart';

class HostWebPreview extends StatefulWidget {
  const HostWebPreview({
    super.key,
    required this.reference,
    required this.source,
  });

  final WebReference reference;
  final ContentPreviewSource source;

  @override
  State<HostWebPreview> createState() => _HostWebPreviewState();
}

class _HostWebPreviewState extends State<HostWebPreview>
    with WidgetsBindingObserver {
  PreviewCancellation? _request;
  String? _text;
  PreviewFailure? _failure;
  String? _poolKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.source.connection.addListener(_checkSource);
    _poolKey = widget.source.connection
        .resolveHost(widget.source.hostKey)
        ?.poolKey;
  }

  void _checkSource() {
    final source = widget.source;
    if (!source.canReadWeb(widget.reference) ||
        source.connection.resolveHost(source.hostKey)?.poolKey != _poolKey) {
      _clear();
    }
  }

  void _clear() {
    _request?.cancel();
    if (_request == null && _text == null && _failure == null) return;
    setState(() {
      _request = null;
      _text = null;
      _failure = null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _clear();
    }
  }

  Future<void> _load() async {
    final source = widget.source;
    final host = source.connection.resolveHost(source.hostKey);
    if (!source.canReadWeb(widget.reference) || host?.poolKey != _poolKey) {
      return;
    }
    final request = PreviewCancellation();
    setState(() {
      _request = request;
      _text = null;
      _failure = null;
    });
    try {
      final text = await source.readWeb(widget.reference, request);
      if (mounted && identical(_request, request) && source.active) {
        setState(() => _text = text);
      }
    } on PreviewFileException catch (error) {
      if (mounted && identical(_request, request)) {
        setState(() => _failure = error.failure);
      }
    } catch (_) {
      if (mounted && identical(_request, request)) {
        setState(() => _failure = PreviewFailure.unavailable);
      }
    } finally {
      if (mounted && identical(_request, request)) {
        setState(() => _request = null);
      }
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.source.connection.removeListener(_checkSource);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = _text;
    final failure = _failure;
    final host = widget.source.hostLabel ?? loc.previewUnknownHost;
    return FractionallySizedBox(
      heightFactor: .84,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$host · ${widget.reference.uri.port}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(loc.previewHostWebReadOnly),
            const SizedBox(height: 8),
            if (_request != null) ...[
              const LinearProgressIndicator(),
              TextButton(onPressed: _clear, child: Text(loc.cancelAction)),
            ] else
              FilledButton(
                onPressed: widget.source.canReadWeb(widget.reference)
                    ? () => unawaited(_load())
                    : null,
                child: Text(
                  text == null && failure == null
                      ? loc.previewHostWebOpen
                      : loc.refreshAction,
                ),
              ),
            if (failure != null)
              Text(switch (failure) {
                PreviewFailure.unsupported => loc.previewUnsupported,
                PreviewFailure.tooLarge => loc.previewTooLarge,
                _ => loc.previewWebFailed,
              }),
            if (text != null)
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    text.isEmpty ? loc.previewHostWebEmpty : text,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
