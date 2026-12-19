import 'package:adaptive_ui/surfaces.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/attachment_models.dart';
import '../../domain/content_reference.dart';

import '../../state/chat_controller.dart';
import '../../state/workspace_controller.dart';
import '../../state/content_preview_source.dart';
import '../../remote/preview_file_reader.dart';
import '../preview/content_preview.dart';
import '../files/catalog.dart';
import 'workspace_browser_page.dart';

Future<List<Entry>> pickRemote(
  BuildContext context,
  WorkspaceController ws,
  String key,
  String path,
  PickMode mode,
) async {
  final pool = ws.connection.resolveHost(key)?.poolKey;
  if (pool == null) return [];
  final entries = await Navigator.push<List<Entry>>(
    context,
    MaterialPageRoute(
      builder: (_) => WorkspaceBrowserPage(
        workspaces: ws,
        rootPath: path,
        hostKey: key,
        mode: mode,
      ),
    ),
  );
  return ws.connection.resolveHost(key)?.poolKey == pool ? entries ?? [] : [];
}

void addReferences(
  BuildContext context,
  ChatController chat,
  String origin,
  List<Entry> entries,
) {
  final conv = chat.activeConversation;
  if (conv == null || conv.id != origin) return;
  final scope = chat.toolScope;
  final host = conv.isLocal
      ? scope?.host
      : chat.connection.resolveHost(conv.hostKey);
  if (host == null || host.fingerprint.isEmpty) return;
  for (final e in entries) {
    if (conv.isLocal &&
        !e.path.startsWith('${scope!.cwd.replaceFirst(RegExp(r"/+$"), "")}/')) {
      continue;
    }
    final id = 'remote:${e.path}';
    if (chat.pendingAttachments.any((a) => a.id == id)) continue;
    if (!chat.addAttachment(
      ComposerAttachment(
        id: id,
        kind: AttachmentKind.file,
        name: e.name,
        mimeType: e.isDirectory
            ? 'inode/directory'
            : 'application/octet-stream',
        sizeBytes: e.sizeBytes,
        remote: RemoteContext(host.poolKey, e.path, directory: e.isDirectory),
      ),
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr(context, '已达到附件上限', 'Attachment limit reached')),
        ),
      );
      break;
    }
  }
}

Future<void> inspectReference(
  BuildContext context,
  ChatController chat,
  WorkspaceController ws,
  ComposerAttachment att,
) async {
  final ref = att.remote!;
  final conv = chat.activeConversation!;
  final key = conv.isLocal ? chat.toolScope?.host.hostKey : conv.hostKey;
  if (key == null) {
    return;
  }
  bool valid() =>
      context.mounted &&
      chat.activeId == conv.id &&
      chat.connection.resolveHost(key)?.poolKey == ref.pool;
  if (!valid()) return;
  final source = ContentPreviewSource(
    connection: chat.connection,
    hostKey: key,
    root: ref.path,
    isCurrent: valid,
  );
  final file = FileReference(ref.path, ref.path);
  final option = await adaptiveSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(title: Text(att.name), subtitle: Text(ref.path)),
          for (final (action, label) in [
            ('open', tr(c, '打开', 'Open')),
            ('copy', tr(c, '拷贝路径', 'Copy path')),
            ('locate', tr(c, '所在目录', 'Enclosing directory')),
            if (!conv.isLocal && !ref.directory)
              (
                'body',
                ref.body == null
                    ? tr(
                        c,
                        '预览并附带文本（最多 64 KiB）',
                        'Preview and attach text (64 KiB max)',
                      )
                    : tr(c, '改为仅引用路径', 'Use path only'),
              ),
            ('remove', tr(c, '移除', 'Remove')),
          ])
            ListTile(title: Text(label), onTap: () => Navigator.pop(c, action)),
        ],
      ),
    ),
  );
  if (!context.mounted || !valid() || option == null) return;
  switch (option) {
    case 'locate':
      final end = ref.path.lastIndexOf('/');
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => WorkspaceBrowserPage(
            workspaces: ws,
            hostKey: key,
            rootPath: end <= 0 ? '/' : ref.path.substring(0, end),
          ),
        ),
      );
    case 'copy':
      await Clipboard.setData(ClipboardData(text: ref.path));
    case 'remove':
      chat.removeAttachment(att.id);
    case 'open':
      if (ref.directory) {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => WorkspaceBrowserPage(
              workspaces: ws,
              hostKey: key,
              rootPath: ref.path,
            ),
          ),
        );
      } else {
        await openContentReference(
          context,
          reference: file,
          label: att.name,
          source: source,
        );
      }
    case 'body':
      String? body;
      if (ref.body == null) {
        try {
          final value = await source.read(file, PreviewCancellation());
          if (value.truncated ||
              value.bytes.length > 65536 ||
              ![
                PreviewFileKind.text,
                PreviewFileKind.markdown,
              ].contains(value.kind)) {
            throw const FormatException();
          }
          body = utf8.decode(value.bytes);
          if (!context.mounted || !valid()) return;
          final ok = await Navigator.of(context, rootNavigator: true)
              .push<bool>(
                MaterialPageRoute<bool>(
                  builder: (c) => Scaffold(
                    appBar: AppBar(
                      title: Text('${att.name} · ${value.bytes.length} B'),

                      actions: [
                        FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: Text(tr(c, '附带此快照', 'Attach snapshot')),
                        ),
                      ],
                    ),
                    body: SafeArea(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(body!),
                      ),
                    ),
                  ),
                ),
              );
          if (!valid() || ok != true) return;
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    context,
                    '无法附带，限可读的 64 KiB 内 UTF-8 文本',
                    'Requires readable UTF-8 text up to 64 KiB',
                  ),
                ),
              ),
            );
          }
          return;
        }
      }
      chat.replaceAttachment(
        att,
        ComposerAttachment(
          id: att.id,
          kind: att.kind,
          name: att.name,
          mimeType: att.mimeType,
          sizeBytes: att.sizeBytes,
          remote: RemoteContext(ref.pool, ref.path, body: body),
        ),
      );
  }
}
