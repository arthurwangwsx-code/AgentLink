import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../core/errors.dart';
import '../domain/agent_capabilities.dart';
import '../domain/attachment_models.dart';
import 'image_sniffer.dart';

class ImageProcessor {
  static const int _passthroughThresholdBytes = 360 * 1024;
  static const int _pngAlphaBudgetBytes = 1080 * 1024;
  static const int _minSidePx = 512;

  /// Validates magic bytes and adaptively resizes/re-encodes images in a
  /// background Isolate to fit within [limits].
  static Future<List<PreparedImage>> prepareImages(
    List<({String name, Uint8List bytes, String? localPath})> inputs,
    ImageCapabilities limits,
  ) async {
    if (inputs.isEmpty) return const [];
    if (inputs.length > limits.maxImagesPerMessage) {
      throw const LinkIssue('imageLimit');
    }
    final perImageBudget = math.min(
      limits.maxImageBytes,
      limits.maxMessageImageBytes ~/ inputs.length,
    );
    final maxDim = math.min(2048, limits.maxDimension);

    final prepared = <PreparedImage>[];
    for (final item in inputs) {
      final result = await Isolate.run(
        () => _processSingle(
          item.name,
          item.bytes,
          perImageBudget,
          maxDim,
          limits.mediaTypes,
        ),
      );
      prepared.add(
        PreparedImage(
          name: item.name,
          mimeType: result.mimeType,
          bytes: result.bytes,
          width: result.width,
          height: result.height,
          localCachePath: item.localPath,
        ),
      );
    }
    return prepared;
  }

  static ({Uint8List bytes, String mimeType, int width, int height})
  _processSingle(
    String name,
    Uint8List raw,
    int maxBytes,
    int maxSide,
    List<String> allowedMediaTypes,
  ) {
    final sniffed = sniffImageMimeType(raw);
    if (sniffed == null) {
      throw const LinkIssue('invalidImage');
    }
    final decoded = img.decodeImage(raw);
    if (decoded == null) {
      throw const LinkIssue('invalidImage');
    }

    // Keep compact original intact when already compliant & non-GIF.
    if (sniffed != 'image/gif' &&
        allowedMediaTypes.contains(sniffed) &&
        raw.length <= _passthroughThresholdBytes &&
        raw.length <= maxBytes &&
        decoded.width <= maxSide &&
        decoded.height <= maxSide) {
      return (
        bytes: raw,
        mimeType: sniffed,
        width: decoded.width,
        height: decoded.height,
      );
    }

    final hasAlpha = _hasTransparency(decoded);
    var targetSide = math.min(
      maxSide,
      math.max(decoded.width, decoded.height),
    );
    var quality = 82;

    while (true) {
      final resized = _fitInside(decoded, targetSide);
      if (hasAlpha && allowedMediaTypes.contains('image/png')) {
        final pngBytes = Uint8List.fromList(img.encodePng(resized, level: 6));
        if (pngBytes.length <= math.min(maxBytes, _pngAlphaBudgetBytes)) {
          return (
            bytes: pngBytes,
            mimeType: 'image/png',
            width: resized.width,
            height: resized.height,
          );
        }
      }

      final jpgBytes = Uint8List.fromList(
        img.encodeJpg(resized, quality: quality),
      );
      if (jpgBytes.length <= maxBytes) {
        return (
          bytes: jpgBytes,
          mimeType: 'image/jpeg',
          width: resized.width,
          height: resized.height,
        );
      }

      if (targetSide <= _minSidePx) {
        if (quality > 55) {
          quality -= 12;
          continue;
        }
        throw const LinkIssue('imageTooLarge');
      }
      targetSide = math.max(_minSidePx, (targetSide * 0.75).round());
    }
  }

  static img.Image _fitInside(img.Image src, int maxSide) {
    if (src.width <= maxSide && src.height <= maxSide) return src;
    if (src.width >= src.height) {
      return img.copyResize(
        src,
        width: maxSide,
        interpolation: img.Interpolation.linear,
      );
    }
    return img.copyResize(
      src,
      height: maxSide,
      interpolation: img.Interpolation.linear,
    );
  }

  static bool _hasTransparency(img.Image image) {
    if (!image.hasAlpha) return false;
    final stepX = math.max(1, image.width ~/ 32);
    final stepY = math.max(1, image.height ~/ 32);
    for (var y = 0; y < image.height; y += stepY) {
      for (var x = 0; x < image.width; x += stepX) {
        final p = image.getPixel(x, y);
        if (p.a < 255) return true;
      }
    }
    return false;
  }
}
