import 'dart:async';

import 'package:flutter/material.dart';

import '../../remote/preview_file_reader.dart';
import 'catalog.dart';

typedef ReadImage = Future<PreviewFile> Function(Entry, PreviewCancellation);

class ThumbnailQueue {
  Future<void> _tail = Future.value();
  Future<PreviewFile?> fetch(
    Entry e,
    ReadImage read,
    PreviewCancellation token,
  ) {
    final job = _tail.then((_) async {
      if (token.cancelled) return null;
      try {
        return await read(e, token);
      } catch (_) {
        return null;
      }
    });
    _tail = job.then((_) {});
    return job;
  }
}

class RemoteImage extends StatefulWidget {
  const RemoteImage({
    super.key,
    required this.file,
    required this.read,
    this.queue,
  });
  final Entry file;
  final ReadImage read;
  final ThumbnailQueue? queue;
  @override
  State<RemoteImage> createState() => _RemoteImageState();
}

class _RemoteImageState extends State<RemoteImage> {
  final token = PreviewCancellation();
  final transform = TransformationController();
  late final result =
      widget.queue?.fetch(widget.file, widget.read, token) ??
      widget.read(widget.file, token);
  @override
  void dispose() {
    token.cancel();
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final small = widget.queue != null;
    final fallback = small
        ? const Icon(Icons.image, color: Colors.teal, size: 48)
        : Text(
            tr(
              context,
              '无法预览，请从菜单下载',
              'Preview unavailable. Download from menu.',
            ),
          );
    return FutureBuilder<PreviewFile?>(
      future: result,
      builder: (c, s) {
        final file = s.data;
        if (file == null || file.kind != PreviewFileKind.image) {
          return !small && s.connectionState != ConnectionState.done
              ? const CircularProgressIndicator()
              : fallback;
        }
        final image = Image.memory(
          file.bytes,
          cacheWidth: small ? 160 : 2048,
          cacheHeight: small ? 160 : 2048,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => fallback,
        );
        if (small) return SizedBox(height: 56, child: image);
        return GestureDetector(
          onDoubleTap: () => transform.value = transform.value.isIdentity()
              ? (Matrix4.identity()..scaleByDouble(2, 2, 1, 1))
              : Matrix4.identity(),
          child: InteractiveViewer(
            transformationController: transform,
            maxScale: 6,
            child: image,
          ),
        );
      },
    );
  }
}

class ImageGallery extends StatefulWidget {
  const ImageGallery({
    super.key,
    required this.images,
    required this.start,
    required this.read,
    required this.catalog,
    required this.action,
  });
  final List<Entry> images;
  final int start;
  final ReadImage read;
  final Catalog catalog;
  final void Function(Entry, String) action;
  @override
  State<ImageGallery> createState() => _ImageGalleryState();
}

class _ImageGalleryState extends State<ImageGallery> {
  late int index = widget.start;
  late final controller = PageController(initialPage: index);
  bool chrome = true;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.images[index];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: chrome
          ? AppBar(
              leading: const CloseButton(),
              title: Text(e.name),
              actions: [
                IconButton(
                  onPressed: () => setState(() => widget.catalog.toggle(e)),
                  icon: Icon(
                    widget.catalog.favorites.containsKey(e.path)
                        ? Icons.star
                        : Icons.star_border,
                  ),
                ),
                for (final id in ['save', 'share'])
                  IconButton(
                    onPressed: () => widget.action(e, id),
                    icon: Icon(id == 'save' ? Icons.download : Icons.ios_share),
                  ),
              ],
            )
          : null,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => chrome = !chrome),
        child: DefaultTextStyle(
          style: const TextStyle(color: Colors.white),
          child: PageView.builder(
            controller: controller,
            itemCount: widget.images.length,
            onPageChanged: (i) {
              setState(() => index = i);
              widget.catalog.visit(widget.images[i]);
            },
            itemBuilder: (_, i) => Center(
              child: RemoteImage(file: widget.images[i], read: widget.read),
            ),
          ),
        ),
      ),
    );
  }
}
