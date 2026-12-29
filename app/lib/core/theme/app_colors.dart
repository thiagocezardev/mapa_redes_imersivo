import 'package:flutter/material.dart';

/// Paleta Mapa: 70% branco, 20% grafite, 10% verde.
class AppColors {
  AppColors._();

  static const accent = Color(0xFF93CA3C);
  static const accentDark = Color(0xFF6E9E26);
  static const accentSoft = Color(0xFFEAF5DA);
  static const graphite = Color(0xFF494949);
  static const graphiteSoft = Color(0xFF8A8A8A);
  static const graphiteFaint = Color(0xFFD9D9D9);
  static const white = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF7F8F6);
  static const warning = Color(0xFFE0A030);
  static const danger = Color(0xFFD9534F);
  static const dangerSoft = Color(0xFFFBE9E8);
  static const dangerLight = Color(0xFFFF8A80);

  static const radius = 20.0;
  static const radiusSmall = 14.0;
  static const gutter = 24.0;

  static const glassOpacity = 0.62;
  static const glassBlur = 22.0;
  static Color get glassBorder => graphite.withValues(alpha: 0.08);
}
