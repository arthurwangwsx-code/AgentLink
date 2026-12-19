import 'package:adaptive_ui/surfaces.dart';

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;

import '../files/file_preferences.dart';
import '../files/catalog.dart' show tr;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/content_reference.dart';
import '../../l10n/app_localizations.dart';
import '../../remote/preview_file_reader.dart';
import '../../state/content_preview_source.dart';
import '../../state/interface_prefs_controller.dart';
import '../chat/reply_text.dart';
import 'host_web_preview.dart';
import 'pdf_preview.dart';
import 'reader_tools.dart';

const previewPlatform = MethodChannel('agent_chat/content_preview');

Future<void> openContentReference(
  BuildContext context, {
  required ContentReference reference,
  required String label,
  LinkOpenMode mode = LinkOpenMode.inAppSheet,
  ContentPreviewSource? source,
  bool options = false,
  Future<void> Function(String path)? onOpenDirectory,
  VoidCallback? onMention,
  Widget? fileActions,
}) async {
  if (source?.active == false) return;
  final loc = AppLocalizations.of(context);
  if (reference is WebReference && !reference.isHostLoopback && !options) {
    try {
      final opened = await previewPlatform.invokeMethod<bool>('openWeb', {
        'url': reference.raw,
        'external': mode == LinkOpenMode.externalBrowser,
      });
      if (opened == true || !context.mounted) return;
    } on PlatformException {
      if (!context.mounted) return;
    } on MissingPluginException {
      if (!context.mounted) return;
    }
    await _showOptions(context, reference, label, source, loc, failed: true);
    return;
  }
  if (reference is WebReference &&
      reference.isHostLoopback &&
      source != null &&
      source.canReadWeb(reference) &&
      !options) {
    await adaptiveSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      requestFocus: false,
      showDragHandle: true,
      builder: (_) => HostWebPreview(reference: reference, source: source),
    );
    return;
  }
  if (reference is FileReference && source != null && !options) {
    await showFilePreview(
      context,
      reference: reference,
      source: source,
      label: label,
      mode: mode,
      onOpenDirectory: onOpenDirectory,
      onMention: onMention,
      fileActions: fileActions,
    );
    return;
  }
  final selected = await _showOptions(context, reference, label, source, loc);
  if (selected != null && context.mounted && source?.active != false) {
    await openContentReference(
      context,
      reference: reference,
      label: label,
      mode: selected,
      source: source,
      onOpenDirectory: onOpenDirectory,
      onMention: onMention,
      fileActions: fileActions,
    );
  }
}

Future<void> showFilePreview(
  BuildContext context, {
  required FileReference reference,
  required FilePreviewOrigin source,
  required String label,
  LinkOpenMode mode = LinkOpenMode.inAppSheet,
  Future<void> Function(String path)? onOpenDirectory,
  VoidCallback? onMention,
  Widget? fileActions,
}) async {
  if (!filePrefs.loaded) await filePrefs.ready;
  if (!context.mounted || !source.active) return;
  Widget page(BuildContext c) => _FilePreviewSheet(
    reference: reference,
    label: label,
    source: source,
    mode: mode,
    onOpenDirectory: onOpenDirectory,
    onMention: onMention,
    fileActions: fileActions,
  );
  final path = filePrefs.flag('sheet')
      ? await adaptiveSheet<String>(
          context: context,
          useRootNavigator: true,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (c) =>
              FractionallySizedBox(heightFactor: .9, child: page(c)),
        )
      : await Navigator.of(context, rootNavigator: true).push<String>(
          Theme.of(context).platform == TargetPlatform.iOS
              ? CupertinoPageRoute<String>(builder: page)
              : MaterialPageRoute<String>(builder: page),
        );
  if (path != null && context.mounted && source.active) {
    await onOpenDirectory?.call(path);
  }
}

Future<LinkOpenMode?> _showOptions(
  BuildContext context,
  ContentReference reference,
  String label,
  ContentPreviewSource? source,
  AppLocalizations loc, {
  bool failed = false,
}) =>
    adaptiveSheet<LinkOpenMode>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      requestFocus: false,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label.isEmpty ? reference.raw : label,
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            SelectableText(reference.raw, maxLines: 4),
            if (failed)
              Text(loc.previewWebFailed)
            else if (reference is WebReference &&
                reference.isHostLoopback &&
                source?.canReadWeb(reference) != true)
              Text(
                loc.previewHostWebUnavailable(
                  source?.hostLabel ?? loc.previewUnknownHost,
                ),
              )
            else if (reference is UnsupportedReference ||
                source == null && reference is FileReference)
              Text(loc.previewUnavailable),
            if (reference is WebReference && !reference.isHostLoopback) ...[
              TextButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, LinkOpenMode.inAppSheet),
                icon: const Icon(Icons.web_outlined),
                label: Text(loc.linkOpenInApp),
              ),
              TextButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, LinkOpenMode.externalBrowser),
                icon: const Icon(Icons.open_in_new),
                label: Text(loc.linkOpenExternal),
              ),
            ],
            if (reference is WebReference &&
                source?.canReadWeb(reference) == true)
              TextButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, LinkOpenMode.inAppSheet),
                icon: const Icon(Icons.dns_outlined),
                label: Text(loc.previewHostWebOpen),
              ),
            if (reference is FileReference && source != null)
              TextButton.icon(
                onPressed: () =>
                    Navigator.pop(sheetContext, LinkOpenMode.inAppSheet),
                icon: const Icon(Icons.description_outlined),
                label: Text(loc.previewFileOpen),
              ),
            TextButton.icon(
              onPressed: () => _copy(sheetContext, reference.raw, loc),
              icon: const Icon(Icons.copy_outlined),
              label: Text(loc.copyCode),
            ),
          ],
        ),
      ),
    ).then((selection) {
      // A failed browser launch also allows selecting the other route once.
      if (failed && selection != null && context.mounted) {
        unawaited(
          _retryWeb(context, reference as WebReference, selection, loc),
        );
        return null;
      }
      return selection;
    });

Future<void> _retryWeb(
  BuildContext context,
  WebReference reference,
  LinkOpenMode mode,
  AppLocalizations loc,
) async {
  try {
    if (await previewPlatform.invokeMethod<bool>('openWeb', {
          'url': reference.raw,
          'external': mode == LinkOpenMode.externalBrowser,
        }) ==
        true) {
      return;
    }
  } on PlatformException {
    // Both platform paths can be unavailable.
  } on MissingPluginException {
    // The source URL is still available to copy.
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(loc.previewWebFailed)));
  }
}

Future<void> _copy(
  BuildContext context,
  String text,
  AppLocalizations loc,
) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(loc.copied)));
  }
}

class _FilePreviewSheet extends StatefulWidget {
  const _FilePreviewSheet({
    required this.reference,
    required this.label,
    required this.source,
    required this.mode,
    this.onOpenDirectory,
    this.onMention,
    this.fileActions,
  });

  final FileReference reference;
  final String label;
  final FilePreviewOrigin source;
  final LinkOpenMode mode;
  final Future<void> Function(String path)? onOpenDirectory;
  final VoidCallback? onMention;
  final Widget? fileActions;

  @override
  State<_FilePreviewSheet> createState() => _FilePreviewSheetState();
}

class _FilePreviewSheetState extends State<_FilePreviewSheet> {
  PreviewCancellation? _request;
  PreviewFile? _file;
  PreviewFailure? _failure;
  String? _actionError;
  bool _usingFile = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    _request?.cancel();
    final request = _request = PreviewCancellation();
    if (_failure != null) setState(() => _failure = null);
    try {
      final file = await widget.source.read(widget.reference, request);
      if (!_accept(request)) return;
      setState(() => _file = file);
      if (file.kind == PreviewFileKind.document && Platform.isIOS) {
        await _withLocalFile(file, share: false);
      }
    } on PreviewFileException catch (error) {
      if (_accept(request)) setState(() => _failure = error.failure);
    } catch (_) {
      if (_accept(request)) {
        setState(() => _failure = PreviewFailure.unavailable);
      }
    }
  }

  bool _accept(PreviewCancellation request) =>
      mounted &&
      identical(_request, request) &&
      !request.cancelled &&
      widget.source.active;

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Future<void> _withLocalFile(PreviewFile file, {required bool share}) async {
    if (_usingFile || !widget.source.active) return;
    final loc = AppLocalizations.of(context);
    final box = context.findRenderObject();
    final shareOrigin = box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    setState(() {
      _usingFile = true;
      _actionError = null;
    });
    Directory? temp;
    try {
      final root = await getTemporaryDirectory();
      temp = await root.createTemp('agentlink-preview-');
      final name = file.path.split('/').last;
      if (name.isEmpty || name == '.' || name == '..') {
        throw const FormatException();
      }
      final local = await File('${temp.path}/$name')
          .writeAsBytes(file.bytes, flush: true);
      if (!mounted || !widget.source.active) return;
      if (share) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(local.path)],
            sharePositionOrigin: shareOrigin,
          ),
        );
      } else if (Platform.isAndroid && name.toLowerCase().endsWith('.pdf')) {
        await showDialog<void>(
          context: context,
          builder: (_) => PdfPreview(path: local.path, title: name),
        );
      } else if (await previewPlatform.invokeMethod<bool>('openFile', {
            'path': local.path,
          }) !=
          true) {
        if (mounted) {
          setState(() => _actionError = loc.previewFileViewerUnavailable);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _actionError = loc.previewFileViewerUnavailable);
      }
    } finally {
      if (temp != null) {
        try {
          await temp.delete(recursive: true);
        } on FileSystemException {
          // The OS also owns the temporary cache's lifecycle.
        }
      }
      if (mounted) setState(() => _usingFile = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final file = _file;
    final name = widget.label.isEmpty
        ? widget.reference.path.split('/').last
        : widget.label;
    final copyLabel = widget.source is ContentPreviewSource
        ? tr(context, '拷贝路径', 'Copy path')
        : tr(context, '拷贝名称', 'Copy name');
    void copy() => _copy(context, widget.reference.path, loc);
    Future<void> options() async {
      final choice = await adaptiveSheet<String>(
        context: context,
        useRootNavigator: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(name),
                subtitle: SelectableText(
                  '${widget.source.hostLabel ?? loc.previewUnknownHost} · ${widget.reference.path}',
                ),
              ),
              if (widget.fileActions != null)
                Center(child: widget.fileActions!),
              ListTile(
                leading: const Icon(Icons.copy),
                title: Text(copyLabel),
                onTap: () => Navigator.pop(c, 'copy'),
              ),
              if (widget.onMention != null)
                ListTile(
                  leading: const Icon(Icons.add_comment_outlined),
                  title: Text(loc.mentionInChatAction),
                  onTap: () => Navigator.pop(c, 'mention'),
                ),
              if (!_usingFile &&
                  file != null &&
                  !file.truncated &&
                  file.kind != PreviewFileKind.directory)
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: Text(loc.shareAction),
                  onTap: () => Navigator.pop(c, 'share'),
                ),
              ListTile(
                leading: const Icon(Icons.tune),
                title: Text(tr(c, '阅读设置', 'Reading settings')),
                onTap: () => Navigator.pop(c, 'settings'),
              ),
            ],
          ),
        ),
      );
      if (!context.mounted) return;
      switch (choice) {
        case 'copy':
          copy();
        case 'mention':
          if (widget.source.active) {
            Navigator.pop(context);
            widget.onMention!();
          }
        case 'share':
          if (file != null) await _withLocalFile(file, share: true);
        case 'settings':
          await openFileSettings(context);
      }
    }

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: GestureDetector(
          onLongPress: copy,
          onTap: options,
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
        ),
        actions: [
          IconButton(
            tooltip: copyLabel,
            icon: const Icon(Icons.copy_outlined, size: 20),
            onPressed: copy,
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            icon: const Icon(Icons.more_horiz),
            onPressed: options,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_actionError case final error?)
              Padding(padding: const EdgeInsets.all(12), child: Text(error)),
            if (file?.truncated == true)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(loc.filePreviewTruncatedNotice),
              ),
            const Divider(height: 1),
            Expanded(child: _body(loc, file)),
          ],
        ),
      ),
    );
  }

  Widget _body(AppLocalizations loc, PreviewFile? file) {
    if (_failure case final failure?) {
      final description = switch (failure) {
        PreviewFailure.outsideWorkspace => loc.previewOutsideWorkspace,
        PreviewFailure.missing => loc.previewMissing,
        PreviewFailure.denied => loc.previewDenied,
        PreviewFailure.unsupported => loc.previewUnsupported,
        PreviewFailure.tooLarge => loc.previewTooLarge,
        PreviewFailure.unavailable => loc.previewSourceUnavailable,
      };
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(description, textAlign: TextAlign.center),
              if (failure == PreviewFailure.unavailable ||
                  failure == PreviewFailure.missing)
                TextButton(
                  onPressed: _load,
                  child: Text(loc.retryReconnectAction),
                ),
            ],
          ),
        ),
      );
    }
    if (file == null) return const Center(child: CircularProgressIndicator());
    late final source = _SourceText(
      text: file.text,
      line: widget.reference.line,
      lastLine: widget.reference.lastLine,
      loc: loc,
    );
    switch (file.kind) {
      case PreviewFileKind.directory:
        return Center(
          child: TextButton.icon(
            onPressed: widget.onOpenDirectory == null
                ? null
                : () => Navigator.pop(context, file.path),
            icon: const Icon(Icons.folder_open),
            label: Text(loc.previewOpenFolder),
          ),
        );
      case PreviewFileKind.image:
        return InteractiveViewer(
          minScale: 1,
          maxScale: 6,
          child: Center(child: _BoundedPreviewImage(file: file)),
        );
      case PreviewFileKind.document:
        return Center(
          child: _usingFile
              ? const CircularProgressIndicator()
              : TextButton.icon(
                  onPressed: () => _withLocalFile(
                    file,
                    share:
                        !Platform.isIOS &&
                        !(Platform.isAndroid &&
                            file.path.toLowerCase().endsWith('.pdf')),
                  ),
                  icon: const Icon(Icons.description_outlined),
                  label: Text(loc.previewFileOpen),
                ),
        );
      case PreviewFileKind.markdown:
        if (widget.reference.line == null) {
          return ReaderTools(
            file: file,
            source: source,
            rendered: (section) => ReplyText(
              section,
              maxChars: PreviewFileReader.textLimit,
              onOpenLink: (context, label, url, options) =>
                  openContentReference(
                    context,
                    reference: ContentReference.parse(url),
                    label: label,
                    source: widget.source.inside(file.path),
                    mode: widget.mode,
                    options: options,
                    onOpenDirectory: widget.onOpenDirectory,
                  ),
            ),
          );
        }
      case PreviewFileKind.text:
        break;
    }
    return widget.reference.line == null
        ? ReaderTools(file: file, source: source)
        : source;
  }
}

class _BoundedPreviewImage extends StatelessWidget {
  const _BoundedPreviewImage({required this.file});
  final PreviewFile file;

  @override
  Widget build(BuildContext context) {
    // Downsample to a bounded decoded size. InteractiveViewer can still scale it.
    return Image.memory(
      file.bytes,
      cacheWidth: 2048,
      cacheHeight: 2048,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) =>
          Text(AppLocalizations.of(context).previewUnsupported),
    );
  }
}

class _SourceText extends StatefulWidget {
  const _SourceText({
    required this.text,
    required this.line,
    required this.lastLine,
    required this.loc,
  });

  final String text;
  final int? line;
  final int? lastLine;
  final AppLocalizations loc;

  @override
  State<_SourceText> createState() => _SourceTextState();
}

class _SourceTextState extends State<_SourceText> {
  ScrollController? _scroll;
  late final _lines = widget.text.split('\n');

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(fontFamily: 'monospace', height: 1.2);
    final height =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * 1.55;
    final target = widget.line;
    final found = target != null && target > 0 && target <= _lines.length;
    final scroll = _scroll ??= ScrollController(
      initialScrollOffset: found ? (target - 1) * height : 0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (target != null && !found)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(widget.loc.previewLineUnavailable(target)),
          ),
        Expanded(
          child: SelectionArea(
            child: ListView.builder(
              controller: scroll,
              itemExtent: height,
              itemCount: _lines.length,
              itemBuilder: (context, index) {
                final line = index + 1;
                final highlight =
                    found &&
                    line >= target &&
                    line <= (widget.lastLine ?? target);
                return ColoredBox(
                  color: highlight
                      ? Theme.of(context).colorScheme.primaryContainer
                      : Colors.transparent,
                  child: Row(
                    children: [
                      if (filePrefs.flag('lines') || target != null)
                        SizedBox(
                          width: 52,
                          child: Text(
                            '$line ',
                            style: style,
                            textAlign: TextAlign.right,
                          ),
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Text(_lines[index], style: style, maxLines: 1),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
