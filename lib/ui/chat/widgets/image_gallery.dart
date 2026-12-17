import 'dart:io';

import 'package:flutter/material.dart';

class ImageGalleryPage extends StatelessWidget {
  final String title;
  final String? localPath;

  const ImageGalleryPage({
    super.key,
    required this.title,
    required this.localPath,
  });

  @override
  Widget build(BuildContext context) {
    final path = localPath;
    final hasFile = path != null && File(path).existsSync();
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: hasFile
            ? InteractiveViewer(
                minScale: 0.8,
                maxScale: 6.0,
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
