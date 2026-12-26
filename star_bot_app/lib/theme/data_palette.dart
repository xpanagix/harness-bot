import 'package:flutter/material.dart';

/// Data colors shared by the usage page and the context breakdown.
/// Values follow the Radix Colors scale (MIT): indigo / violet / amber / teal
/// step 11 in light, step 9-10 in dark, so every chart and segment reads as one
/// low-saturation family on both surfaces.
class DataPalette {
  const DataPalette({
    required this.ink,
    required this.blue,
    required this.violet,
    required this.amber,
    required this.teal,
    required this.heat,
    required this.shares,
  });

  final Color ink, blue, violet, amber, teal;
  final List<Color> heat, shares;
  Color get conversation => ink;
  Color get tools => blue;
  Color get system => violet;
  Color get reserved => amber;
  Color get spend => teal;
  Color get tokens => blue;
  Color get output => amber;

  static DataPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  static const light = DataPalette(
    ink: Color(0xFF1C2024),
    blue: Color(0xFF3A5CCC),
    violet: Color(0xFF654DC4),
    amber: Color(0xFFAD5700),
    teal: Color(0xFF008573),
    heat: [
      Color(0xFFE6F5F2),
      Color(0xFFB6E3DC),
      Color(0xFF5FC4B4),
      Color(0xFF008573),
    ],
    shares: [
      Color(0xFF3A5CCC),
      Color(0xFF654DC4),
      Color(0xFF008573),
      Color(0xFFAD5700),
      Color(0xFF6F6E77),
      Color(0xFF2B7A4B),
    ],
  );

  static const dark = DataPalette(
    ink: Color(0xFFEDEEF0),
    blue: Color(0xFF8DA2FB),
    violet: Color(0xFFB49BFF),
    amber: Color(0xFFF5B544),
    teal: Color(0xFF26BBA8),
    heat: [
      Color(0xFF0E2C29),
      Color(0xFF17514A),
      Color(0xFF1F7A6F),
      Color(0xFF2FCDB8),
    ],
    shares: [
      Color(0xFF8DA2FB),
      Color(0xFFB49BFF),
      Color(0xFF26BBA8),
      Color(0xFFF5B544),
      Color(0xFFA8B3C4),
      Color(0xFF4CC38A),
    ],
  );
}
