import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Fundo branco com formas geométricas. [variant] espelha a composição
/// para cada tela ter um desenho próprio.
class GeometricBackground extends StatelessWidget {
  const GeometricBackground({super.key, required this.child, this.variant = 0});

  final Widget child;
  final int variant;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(
            color: AppColors.white,
            child: CustomPaint(painter: _FormasPainter(variant)),
          ),
        ),
        child,
      ],
    );
  }
}

class _FormasPainter extends CustomPainter {
  _FormasPainter(this.variant);

  final int variant;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final espelhar = variant.isOdd;
    canvas.save();
    if (espelhar) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    final desloc = (variant % 3) * 0.06;

    // Círculo verde grande no topo direito
    final verde = Paint()..color = AppColors.accent.withValues(alpha: 0.85);
    canvas.drawCircle(Offset(w * (0.92 - desloc), h * 0.06), w * 0.34, verde);

    // Quadrado grafite girado, meio para fora da lateral esquerda
    canvas.save();
    canvas.translate(-w * 0.04, h * (0.34 + desloc));
    canvas.rotate(math.pi / 7);
    final quadrado = Paint()..color = AppColors.graphite.withValues(alpha: 0.9);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w * 0.22, height: w * 0.22), const Radius.circular(18)),
      quadrado,
    );
    canvas.restore();

    // Anel contornado
    final anel = Paint()
      ..color = AppColors.graphite.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14;
    canvas.drawCircle(Offset(w * 0.86, h * (0.58 - desloc)), w * 0.16, anel);

    // Triângulo verde claro
    final tri = Paint()..color = AppColors.accent.withValues(alpha: 0.28);
    final path = Path()
      ..moveTo(w * 0.10, h * 0.86)
      ..lineTo(w * 0.36, h * 0.80)
      ..lineTo(w * 0.24, h * 0.98)
      ..close();
    canvas.drawPath(path, tri);

    // Círculo grafite suave embaixo
    canvas.drawCircle(Offset(w * 0.78, h * 0.96), w * 0.22, Paint()..color = AppColors.graphite.withValues(alpha: 0.08));

    // Quadradinho verde no topo
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.12, h * 0.07, 14, 14), const Radius.circular(3)),
      Paint()..color = AppColors.accent,
    );

    // Grade 4x4 de pontos
    final ponto = Paint()..color = AppColors.graphite.withValues(alpha: 0.12);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        canvas.drawCircle(Offset(w * 0.58 + i * 14, h * (0.24 + desloc) + j * 14), 2.4, ponto);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FormasPainter oldDelegate) => oldDelegate.variant != variant;
}
