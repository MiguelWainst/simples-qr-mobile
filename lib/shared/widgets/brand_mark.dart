import 'package:flutter/material.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({this.size = 36, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _BrandMarkPainter()),
    ),
  );
}

class _BrandMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);
    final paint = Paint()..color = const Color(0xFFA63D24);
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, 64, 64, const Radius.circular(16)),
      paint,
    );
    paint.color = const Color(0xFFFFF5E9);
    paint.style = PaintingStyle.stroke;
    paint.strokeWidth = 4;
    for (final corner in const [
      Offset(17, 17),
      Offset(37, 17),
      Offset(17, 37),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          corner & const Size.square(10),
          const Radius.circular(2),
        ),
        paint,
      );
    }
    paint.style = PaintingStyle.fill;
    for (final dot in const [Offset(35, 35), Offset(43, 43)]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          dot & const Size.square(6),
          const Radius.circular(1.5),
        ),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) => false;
}
