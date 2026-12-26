import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../theme/app_theme.dart';

/// Shared liquid-glass material for Star Bot's chrome.
///
/// Light mode reads as an inflated white glass pill: a translucent white
/// body that lets the page ghost through, a bright top sheen, a hairline
/// edge from the lens rim, and a soft shadow underneath. The body carries
/// no brand tint — the depth comes from the material, not from color.
/// Dark mode keeps the same physics on a near-black backdrop.
class BrandGlass extends StatelessWidget {
  const BrandGlass({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 24),
    this.quality = GlassQuality.premium,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final LiquidShape shape;
  final GlassQuality quality;

  static const _lightShadow = <BoxShadow>[
    BoxShadow(
      color: Color(0x10000000),
      blurRadius: 26,
      spreadRadius: -8,
      offset: Offset(0, 10),
    ),
    BoxShadow(
      color: Color(0x0A000000),
      blurRadius: 6,
      spreadRadius: -1,
      offset: Offset(0, 2),
    ),
  ];

  /// Top-light sheen, clipped by the glass shape. Over a white page it is
  /// invisible; over content it gives the body the inflated look.
  static const _sheen = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0x73FFFFFF),
      Color(0x2EFFFFFF),
      Color(0x00FFFFFF),
      Color(0x14FFFFFF),
    ],
    stops: [0, 0.26, 0.66, 1],
  );

  static const _lightSettings = LiquidGlassSettings(
    thickness: 34,
    blur: 14,
    bodyMode: GlassBodyMode.clear,
    glassColor: Color(0x9EFFFFFF),
    refractiveIndex: 1.24,
    lensModel: GlassLensModel.paraxial,
    lightAngle: math.pi / 2,
    lightIntensity: 0.35,
    saturation: 1.0,
    chromaticAberration: 0,
    fresnelStrength: 0.55,
    rimShade: 0.5,
    rimShadeEnds: 0.2,
    rimLight: 1.15,
    edgeAbsorption: 0.03,
    shadowElevation: 0,
    shadow: _lightShadow,
  );

  static const _darkSettings = LiquidGlassSettings(
    thickness: 30,
    blur: 10,
    bodyMode: GlassBodyMode.clear,
    glassColor: Color(0x2BFFFFFF),
    refractiveIndex: 1.24,
    lensModel: GlassLensModel.paraxial,
    lightAngle: -math.pi / 2,
    lightIntensity: 0.2,
    saturation: 1.0,
    chromaticAberration: 0,
    fresnelStrength: 0.45,
    rimShade: 0.9,
    rimShadeEnds: 0,
    rimLight: 1.2,
    bodyShade: 0.24,
    edgeAbsorption: 0.03,
    shadowElevation: 0,
    shadow: <BoxShadow>[],
  );

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark
        ? child
        : Stack(
            fit: StackFit.passthrough,
            children: [
              const Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: _sheen),
                  ),
                ),
              ),
              child,
            ],
          );
    return GlassContainer(
      useOwnLayer: false,
      quality: quality,
      shape: shape,
      padding: padding,
      margin: margin,
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      settings: dark ? _darkSettings : _lightSettings,
      child: surface,
    );
  }
}

/// Static backdrop. Kept pure white so the glass itself carries the design:
/// anything colored here would tint the refraction and hide the material.
class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return IgnorePointer(
      child: ColoredBox(color: palette.bg, child: const SizedBox.expand()),
    );
  }
}
