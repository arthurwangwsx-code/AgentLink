import 'package:adaptive_ui/surfaces.dart';

import 'dart:typed_data';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../remote/preview_file_reader.dart';
import '../../state/workspace_controller.dart';
import '../../transport/chat_transport.dart';
import '../preview/content_preview.dart';
import 'catalog.dart';

class FileRequest {
  FileRequest(this.ws, this.key, this.pool);
  final WorkspaceController ws;
  final String key, pool;
  TransportChannel? channel;
  bool cancelled = false;
  bool get active =>
      !cancelled && ws.connection.resolveHost(key)?.poolKey == pool;
  void cancel() {
    cancelled = true;
    channel?.close();
  }

  Future<void> read(
    Entry e,
    String action,
    IOSink sink,
    ValueChanged<int> progress,
  ) async {
    final c = ws.connection, h = c.resolveHost(key);
    if (h == null || h.fingerprint.isEmpty || c.isDemoMode || !active) {
      throw StateError('Host unavailable');
    }
    final auth = await c.credentialForHost(h);
    if (!active) throw StateError('Host changed');
    final ch = channel = await c.transports
        .resolve(h.transport)
        .openCommand(h, auth, PreviewFileReader.exportCommand(e.path, action));
    final err = ch.stderr.listen((_) {});
    var count = 0;
    try {
      if (!active) throw StateError('Cancelled');
      await for (final chunk in ch.stdout.timeout(
        const Duration(seconds: 30),
      )) {
        count += chunk.length;
        if (!active || (action != 'download' && count > 1048576)) {
          throw StateError('Interrupted');
        }
        sink.add(chunk);
        await sink.flush();
        progress(count);
      }
      await ch.done.timeout(const Duration(seconds: 10));
      if (ch.exitCode != 0 || !active) {
        throw StateError('Unavailable or access denied');
      }
    } finally {
      await err.cancel();
      await ch.close();
      channel = null;
    }
  }
}

Future<void> exportFiles(
  BuildContext context,
  FileRequest request,
  List<Entry> files,
  String action,
) async {
  final box = context.findRenderObject() as RenderBox;
  final origin = box.localToGlobal(Offset.zero) & box.size;
  final progress = ValueNotifier<String>('');
  final nav = Navigator.of(context, rootNavigator: true);
  final dialog = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder(
          valueListenable: progress,
          builder: (_, value, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [Text(value), const LinearProgressIndicator()],
          ),
        ),
        actions: [
          TextButton(
            onPressed: request.cancel,
            child: Text(MaterialLocalizations.of(c).cancelButtonLabel),
          ),
        ],
      ),
    ),
  );
  unawaited(nav.push(dialog));
  Directory? temp;
  try {
    temp = await (await getTemporaryDirectory()).createTemp(
      'agentlink-preview-',
    );
    final output = <XFile>[];
    for (final e in files) {
      if (e.name.contains('/') || ['', '.', '..'].contains(e.name)) {
        throw const FormatException();
      }
      final file = File('${temp.path}/${e.name}');
      if (await file.exists()) throw StateError('Duplicate name');
      final sink = file.openWrite();
      progress.value = e.name;
      try {
        await request.read(
          e,
          ['info', 'archive', 'size'].contains(action) ? action : 'download',
          sink,
          (n) => progress.value = '${e.name}\n${size(n)}',
        );
      } finally {
        await sink.close();
      }
      if (!context.mounted || !request.active) return;
      if (action == 'save') {
        if (await FilePicker.saveFileFromStream(
              fileName: e.name,
              data: file.openRead().map((b) => Uint8List.fromList(b)),
            ) ==
            null) {
          return;
        }
      } else if (action == 'open') {
        if (await previewPlatform.invokeMethod<bool>('openFile', {
              'path': file.path,
            }) !=
            true) {
          throw UnsupportedError(e.name);
        }
      } else if (action == 'share') {
        output.add(XFile(file.path));
      } else {
        final detail = await file.readAsString(encoding: utf8);
        if (!context.mounted) return;
        if (dialog.isActive) nav.removeRoute(dialog);
        await adaptiveSheet<void>(
          useRootNavigator: true,
          context: context,
          showDragHandle: true,
          builder: (_) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: SelectableText(
                '${e.path}\n\n${e.modifiedAtMs > 0 ? DateTime.fromMillisecondsSinceEpoch(e.modifiedAtMs) : ""}\n$detail',
              ),
            ),
          ),
        );
      }
    }
    if (output.isNotEmpty && context.mounted && request.active) {
      await SharePlus.instance.share(
        ShareParams(files: output, sharePositionOrigin: origin),
      );
    }
  } catch (error) {
    if (context.mounted && !request.cancelled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${tr(context, "操作失败", "Failed")} · $error')),
      );
    }
  } finally {
    if (dialog.isActive) nav.removeRoute(dialog);
    if (temp != null) await temp.delete(recursive: true);
  }
}
