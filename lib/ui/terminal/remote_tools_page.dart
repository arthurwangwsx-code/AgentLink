import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../remote/remote_tools.dart';

class RemoteToolsPage extends StatefulWidget {
  final String host;
  final String cwd;
  final RemoteTools tools;
  const RemoteToolsPage({
    super.key,
    required this.host,
    required this.cwd,
    required this.tools,
  });
  @override
  State<RemoteToolsPage> createState() => _ToolsState();
}

class _ToolsState extends State<RemoteToolsPage> {
  late String dir = widget.cwd;
  List<SftpName> entries = [];
  bool busy = false, cancel = false, loaded = false;
  String status = '';
  TunnelKind kind = TunnelKind.local;
  final bind = TextEditingController(text: '8080');
  final target = TextEditingController(text: '127.0.0.1');
  final destination = TextEditingController(text: '8080');
  @override
  void dispose() {
    cancel = true;
    bind.dispose();
    target.dispose();
    destination.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      cancel = false;
      status = '';
    });
    try {
      await operation();
    } catch (e) {
      status = cancel
          ? '已取消，部分上传文件可能保留'
          : '操作失败 · ${e.runtimeType}，请检查连接、权限及名称冲突';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(String label, String path) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(label),
          content: Text('${widget.host}\n$path'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('确认'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> list(String path) => widget.tools.files(widget.host, (s) async {
    final absolute = await s.absolute(path);
    final files = await s.listdir(absolute);
    entries =
        files
            .where(
              (e) =>
                  !['.', '..'].contains(e.filename) &&
                  !e.filename.contains('/'),
            )
            .toList()
          ..sort((a, b) => a.filename.compareTo(b.filename));
    dir = absolute;
    loaded = true;
  });
  void progress(int count) {
    if (cancel || !mounted) throw StateError('cancelled');
    setState(() => status = '$count bytes');
  }

  Future<void> upload() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty || !mounted) return;
    final file = picked.first.xFile;
    final path = childPath(dir, file.name);
    if (!await confirm('上传新文件，不覆盖已有文件', path) || !mounted) return;
    final size = await file.length();
    await widget.tools.files(
      widget.host,
      (s) => uploadNew(s, path, file.openRead(), size, progress),
    );
    await list(dir);
    status = '已上传 · $size bytes';
  }

  Future<void> download(String name) async {
    final path = childPath(dir, name);
    final scratch = await (await getTemporaryDirectory()).createTemp('sftp-');
    try {
      final local = File(childPath(scratch.path, name));
      await widget.tools.files(widget.host, (s) async {
        final file = await s.open(path);
        try {
          final size = (await file.stat()).size;
          int count = 0;
          await file
              .read()
              .map((chunk) {
                count += chunk.length;
                progress(count);
                return chunk;
              })
              .cast<List<int>>().pipe(local.openWrite());
          if (size != null && size != count) {
            throw StateError('Incomplete download');
          }
        } finally {
          await file.close();
        }
      });
      if (!mounted || cancel) return;
      final box = context.findRenderObject()! as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(local.path)],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } finally {
      await scratch.delete(recursive: true);
    }
  }

  Widget files() => Column(
    children: [
      ListTile(
        title: Text(dir),
        leading: IconButton(
          icon: const Icon(Icons.arrow_upward),
          onPressed: !loaded || busy || dir == '/'
              ? null
              : () => run(() => list('$dir/..')),
        ),
        trailing: IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: busy ? null : () => run(() => list(dir)),
        ),
      ),
      if (!loaded)
        FilledButton(
          onPressed: busy ? null : () => run(() => list(dir)),
          child: const Text('连接 SFTP'),
        )
      else
        OutlinedButton.icon(
          onPressed: busy ? null : () => run(upload),
          icon: const Icon(Icons.upload),
          label: const Text('上传到此目录'),
        ),
      Expanded(
        child: ListView.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final item = entries[i];
            return ListTile(
              leading: Icon(
                item.attr.isDirectory ? Icons.folder : Icons.download,
              ),
              title: Text(item.filename),
              onTap: busy
                  ? null
                  : () => run(
                      () => item.attr.isDirectory
                          ? list(childPath(dir, item.filename))
                          : download(item.filename),
                    ),
            );
          },
        ),
      ),
    ],
  );
  Widget tunnels() => ListenableBuilder(
    listenable: widget.tools,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<TunnelKind>(
          segments: const [
            ButtonSegment(value: TunnelKind.local, label: Text('本地')),
            ButtonSegment(value: TunnelKind.remote, label: Text('远程')),
            ButtonSegment(value: TunnelKind.socks, label: Text('SOCKS5')),
          ],
          selected: {kind},
          onSelectionChanged: (v) => setState(() => kind = v.single),
        ),
        TextField(
          controller: bind,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '监听端口 · 127.0.0.1'),
        ),
        if (kind != TunnelKind.socks) ...[
          TextField(
            controller: target,
            decoration: const InputDecoration(labelText: '目标地址'),
          ),
          TextField(
            controller: destination,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '目标端口'),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy
              ? null
              : () => run(() async {
                  final spec = TunnelSpec(
                    kind,
                    int.parse(bind.text),
                    target.text.trim(),
                    int.tryParse(destination.text) ?? 0,
                  );
                  if (await confirm('启动转发', spec.label) && mounted) {
                    await widget.tools.start(widget.host, spec);
                  }
                }),
          child: const Text('启动转发'),
        ),
        for (final entry in widget.tools.running.entries)
          if (entry.value.host == widget.host)
            ListTile(
              title: Text(entry.value.spec.label),
              trailing: IconButton(
                onPressed: busy ? null : () => run(entry.key.close),
                icon: const Icon(Icons.stop_circle_outlined),
              ),
            ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.tools.connection.hostDisplayLabel(widget.host) ?? widget.host,
        ),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'SFTP'),
            Tab(text: '端口转发'),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (busy) const LinearProgressIndicator(),
            if (status.isNotEmpty)
              ListTile(
                title: Text(status),
                trailing: busy
                    ? TextButton(
                        onPressed: () => cancel = true,
                        child: const Text('取消传输'),
                      )
                    : null,
              ),
            Expanded(child: TabBarView(children: [files(), tunnels()])),
          ],
        ),
      ),
    ),
  );
}
