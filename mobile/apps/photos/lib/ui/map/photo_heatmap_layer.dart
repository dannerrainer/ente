import "dart:math";
import "dart:ui" as ui;

import "package:flutter_map/flutter_map.dart";
import "package:latlong2/latlong.dart";
import "package:material_ui/material_ui.dart";

const _strengthPerGroup = 0.12;
const _opacity = 0.55;

/// Blob radius in logical pixels. Blobs shrink when zoomed in close, so single places stay small.
double _radiusAt(double zoom) {
  const farZoom = 10.0, closeZoom = 16.0, farRadius = 15.0, closeRadius = 11.0;
  final t = ((zoom - farZoom) / (closeZoom - farZoom)).clamp(0.0, 1.0);
  return farRadius + (closeRadius - farRadius) * t;
}

/// Bell-shaped falloff of one blob. Its long tail lets nearby places join into one shape.
const _sigmaPerRadius = 0.45;
const _kernelSigmas = 3.5;
final _kernelStops = [for (var i = 0; i <= 12; i++) i / 12];
final _kernelFalloff = [
  for (final t in _kernelStops) exp(-pow(_kernelSigmas * t, 2) / 2),
];

const _bands = [
  _ColorBand(color: Color(0xFF7C83FD), threshold: 0.015, ramp: 0.02),
  _ColorBand(color: Color(0xFF4CC3C0), threshold: 0.12, ramp: 0.08),
  _ColorBand(color: Color(0xFFF2D046), threshold: 0.26, ramp: 0.1),
  _ColorBand(color: Color(0xFFF0649B), threshold: 0.48, ramp: 0.12),
];

class PhotoHeatmapLayer extends StatefulWidget {
  final List<LatLng> points;

  const PhotoHeatmapLayer({super.key, required this.points});

  @override
  State<PhotoHeatmapLayer> createState() => _PhotoHeatmapLayerState();
}

class _PhotoHeatmapLayerState extends State<PhotoHeatmapLayer> {
  final _groupsByZoom = <int, List<_Group>>{};

  @override
  void reassemble() {
    super.reassemble();
    _groupsByZoom.clear();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final zoom = camera.zoom.round();
    final groups = _groupsByZoom[zoom] ??= _group(widget.points, camera, zoom);
    return MobileLayerTransformer(
      child: CustomPaint(
        painter: _HeatmapPainter(groups: groups, camera: camera),
        size: camera.size,
        isComplex: true,
      ),
    );
  }
}

/// Merges photos that fall into the same blob-sized cell, so a burst of photos at one place does not saturate the color.
List<_Group> _group(List<LatLng> points, MapCamera camera, int zoom) {
  final cellSize = _radiusAt(zoom.toDouble()) * 0.75;
  final cells = <(int, int), List<LatLng>>{};
  for (final point in points) {
    final pixel = camera.projectAtZoom(point, zoom.toDouble());
    final key = ((pixel.dx / cellSize).floor(), (pixel.dy / cellSize).floor());
    (cells[key] ??= []).add(point);
  }

  return [
    for (final cellPoints in cells.values)
      _Group(
        center: LatLng(
          cellPoints.map((p) => p.latitude).reduce((a, b) => a + b) /
              cellPoints.length,
          cellPoints.map((p) => p.longitude).reduce((a, b) => a + b) /
              cellPoints.length,
        ),
        strength: min(
          1.0,
          _strengthPerGroup * (1 + log(cellPoints.length) / log(5)),
        ),
      ),
  ];
}

class _HeatmapPainter extends CustomPainter {
  final List<_Group> groups;
  final MapCamera camera;

  _HeatmapPainter({required this.groups, required this.camera});

  @override
  void paint(Canvas canvas, Size size) {
    final density = _paintDensity(size);
    if (density == null) return;

    final bounds = Offset.zero & size;
    canvas.saveLayer(
      bounds,
      Paint()..color = const Color.fromRGBO(0, 0, 0, _opacity),
    );
    for (final band in _bands) {
      canvas.saveLayer(bounds, Paint()..colorFilter = band.filter);
      canvas.drawPicture(density);
      canvas.restore();
    }
    canvas.restore();
    density.dispose();
  }

  /// Adds up one soft circle per group. The summed alpha is the density.
  ui.Picture? _paintDensity(Size size) {
    final radius = _radiusAt(camera.zoom) * _sigmaPerRadius * _kernelSigmas;
    final visible = (Offset.zero & size).inflate(radius);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..blendMode = BlendMode.plus;
    var isEmpty = true;
    for (final group in groups) {
      final offset = camera.getOffsetFromOrigin(group.center);
      if (!visible.contains(offset)) continue;
      isEmpty = false;
      paint.shader = ui.Gradient.radial(offset, radius, [
        for (final falloff in _kernelFalloff)
          Color.fromRGBO(255, 255, 255, group.strength * falloff),
      ], _kernelStops);
      canvas.drawCircle(offset, radius, paint);
    }
    final picture = recorder.endRecording();
    if (isEmpty) {
      picture.dispose();
      return null;
    }
    return picture;
  }

  @override
  bool shouldRepaint(_HeatmapPainter oldDelegate) =>
      groups != oldDelegate.groups || camera != oldDelegate.camera;
}

class _Group {
  final LatLng center;
  final double strength;

  const _Group({required this.center, required this.strength});
}

/// Paints the band color where the density is above [threshold], fading in over [ramp].
class _ColorBand {
  final Color color;
  final double threshold;
  final double ramp;

  const _ColorBand({
    required this.color,
    required this.threshold,
    required this.ramp,
  });

  ColorFilter get filter => ColorFilter.matrix(<double>[
    0, 0, 0, 0, color.r * 255, //
    0, 0, 0, 0, color.g * 255, //
    0, 0, 0, 0, color.b * 255, //
    0, 0, 0, 1 / ramp, -threshold / ramp * 255,
  ]);
}
