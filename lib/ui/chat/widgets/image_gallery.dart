import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

class ImageGalleryPage extends StatelessWidget {
  final String title;
  final String? localPath;
  final Uint8List? bytes;

  const ImageGalleryPage({
    super.key,
    required this.title,
    this.localPath,
    this.bytes,
  });

  @override
  Widget build(BuildContext context) {
    final path = localPath;
    final hasBytes = bytes != null && bytes!.isNotEmpty;
    final hasFile = !hasBytes && path != null && File(path).existsSync();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: hasBytes
            ? InteractiveViewer(
                minScale: 0.8,
                maxScale: 8.0,
                child: Image.memory(bytes!),
              )
            : hasFile
            ? InteractiveViewer(
                minScale: 0.8,
                maxScale: 8.0,
                child: Image.file(File(path)),
              )
            : const Icon(
                Icons.image_not_supported_outlined,
                color: Colors.white54,
                size: 48,
              ),
      ),
    );
  }
}
