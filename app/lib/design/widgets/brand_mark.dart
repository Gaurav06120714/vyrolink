import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../tokens.dart';

/// The VYRO LINK mark: a V whose right arm hops to its destination. Same
/// geometry as brand/make_brand.py (1024-unit square), so the icon, the
/// launch screens and the app always match.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: _MarkPainter(color)),
  );
}

/// The app icon as a rounded tile: the mark on brand blue.
class BrandTile extends StatelessWidget {
  const BrandTile({super.key, this.size = 96});

  final double size;

  static const blue = Color(0xFF1F4FD8);
  static const paper = Color(0xFFF6F6F3);

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'VYRO LINK',
    image: true,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: blue, borderRadius: BorderRadius.circular(size * 0.225)),
      child: BrandMark(size: size, color: paper),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color);

  final Color color;

  static const _w = 84.0;
  static const _a = Offset(286, 270), _v = Offset(512, 758), _b = Offset(738, 270);
  // Solid parts of the right arm, as edge positions along V→B.
  static const _hops = [(0.0, 0.47), (0.57, 0.80)];
  static const _dotR = _w / 2 * 1.12;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 1024);
    final stroke = Paint()
      ..color = color
      ..strokeWidth = _w
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(_a, _v, stroke);
    final r = _w / 2 / (_b - _v).distance;
    for (final (e0, e1) in _hops) {
      final t0 = e0 == 0 ? 0.0 : e0 + r;
      canvas.drawLine(Offset.lerp(_v, _b, t0)!, Offset.lerp(_v, _b, math.max(t0, e1 - r))!, stroke);
    }
    canvas.drawCircle(_b, _dotR, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}

/// The first frame while the encrypted store opens: the same tile as the
/// launch screen, on the app background, so start-up has no blank flash.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: VlColors.of(context).bg,
    child: const Center(child: BrandTile()),
  );
}
