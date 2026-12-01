import 'package:flutter/services.dart';

/// Renders a part of a photo as a JPEG. Android only.
class CastCropClient {
  static const _channel = MethodChannel('io.ente.photos.platform/cast_crop');

  /// The photo size after the EXIF rotation.
  Future<Size> orientedSize(String path) async {
    final size = (await _channel.invokeListMethod<int>('orientedSize', {
      'path': path,
    }))!;
    return Size(size[0].toDouble(), size[1].toDouble());
  }

  /// Writes [region] (0 to 1, after the EXIF rotation) of [path] to [outPath]
  /// as a JPEG of [width] x [height].
  Future<void> crop({
    required String path,
    required Rect region,
    required int width,
    required int height,
    required String outPath,
  }) {
    return _channel.invokeMethod('crop', {
      'path': path,
      'region': [region.left, region.top, region.right, region.bottom],
      'width': width,
      'height': height,
      'outPath': outPath,
    });
  }
}
