import 'package:flutter/material.dart';

export '../design/widgets/app_icons.dart';

const Curve kAppCurve = Cubic(0.22, 0.61, 0.36, 1);
const Curve kEmphasisCurve = Cubic(0.16, 1, 0.3, 1);
const Duration kAppDuration = Duration(milliseconds: 240);
const Duration kAppSlowDuration = Duration(milliseconds: 460);

const double kRadiusXs = 8;
const double kRadiusSm = 10;
const double kRadiusMd = 12;
const double kRadiusLg = 14;
const double kRadiusXl = 18;
const double kRadiusXxl = 24;
const double kRadiusPill = 999;

@immutable
class StarPalette extends ThemeExtension<StarPalette> {
  const StarPalette({
    required this.bg,
    required this.surface,
    required this.surfaceHigh,
    required this.drawer,
    required this.border,
    required this.text,
    required this.muted,
    required this.faint,
    required this.lime,
    required this.limeSoft,
    required this.shimmer,
    required this.onLime,
    required this.limeFill,
    required this.onLimeFill,
    required this.userBubble,
    required this.userText,
    required this.danger,
    required this.dangerSoft,
    required this.warning,
    required this.warningSoft,
    required this.shadow,
    required this.cardShadow,
    required this.cardTop,
    required this.topGlow,
    required this.sky,
    required this.skySoft,
    required this.lilac,
    required this.lilacSoft,
    required this.apricot,
    required this.apricotSoft,
    required this.rose,
    required this.roseSoft,
    required this.mint,
    required this.mintSoft,
  });

  final Color bg;
  final Color surface;
  final Color surfaceHigh;
  final Color drawer;
  final Color border;
  final Color text;
  final Color muted;
  final Color faint;
  final Color lime;
  final Color limeSoft;
  final Color shimmer;
  final Color onLime;
  final Color limeFill;
  final Color onLimeFill;
  final Color userBubble;
  final Color userText;
  final Color danger;
  final Color dangerSoft;
  final Color warning;
  final Color warningSoft;
  final Color shadow;
  final Color cardShadow;
  final Color cardTop;
  final Color topGlow;
  final Color sky;
  final Color skySoft;
  final Color lilac;
  final Color lilacSoft;
  final Color apricot;
  final Color apricotSoft;
  final Color rose;
  final Color roseSoft;
  final Color mint;
  final Color mintSoft;

  static const dark = StarPalette(
    bg: Color(0xFF0C0C0D),
    surface: Color(0xFF161618),
    surfaceHigh: Color(0xFF1F1F22),
    drawer: Color(0xFF101012),
    border: Color(0x1FFFFFFF),
    text: Color(0xFFF2F2F7),
    muted: Color(0xFFA1A1A6),
    faint: Color(0xFF6E6E73),
    lime: Color(0xFFE5E5EA),
    limeSoft: Color(0x1FFFFFFF),
    shimmer: Color(0xFFFFFFFF),
    onLime: Color(0xFF111112),
    limeFill: Color(0xFFF2F2F7),
    onLimeFill: Color(0xFF111112),
    userBubble: Color(0xFF26262A),
    userText: Color(0xFFF2F2F7),
    danger: Color(0xFFF08A80),
    dangerSoft: Color(0x1FF08A80),
    warning: Color(0xFFEAC078),
    warningSoft: Color(0x1FEAC078),
    shadow: Color(0xCC000000),
    cardShadow: Color(0x38000000),
    cardTop: Color(0xFF161618),
    topGlow: Color(0x00000000),
    sky: Color(0xFFC7C7CC),
    skySoft: Color(0x1FFFFFFF),
    lilac: Color(0xFFC7C7CC),
    lilacSoft: Color(0x1FFFFFFF),
    apricot: Color(0xFFC7C7CC),
    apricotSoft: Color(0x1FFFFFFF),
    rose: Color(0xFFC7C7CC),
    roseSoft: Color(0x1FFFFFFF),
    mint: Color(0xFFD1D1D6),
    mintSoft: Color(0x1FFFFFFF),
  );

  static const light = StarPalette(
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFF5F5F7),
    drawer: Color(0xFFFFFFFF),
    border: Color(0xFFE6E6EA),
    text: Color(0xFF1C1C1E),
    muted: Color(0xFF6E6E73),
    faint: Color(0xFFA1A1A6),
    lime: Color(0xFF1C1C1E),
    limeSoft: Color(0xFFF2F2F4),
    shimmer: Color(0xFFC7C7CC),
    onLime: Color(0xFFFFFFFF),
    limeFill: Color(0xFF1C1C1E),
    onLimeFill: Color(0xFFFFFFFF),
    userBubble: Color(0xFFF2F2F4),
    userText: Color(0xFF1C1C1E),
    danger: Color(0xFFB4433B),
    dangerSoft: Color(0xFFFBEDEA),
    warning: Color(0xFF8F6614),
    warningSoft: Color(0xFFFAF2DF),
    shadow: Color(0x1F000000),
    cardShadow: Color(0x0A000000),
    cardTop: Color(0xFFFFFFFF),
    topGlow: Color(0x00000000),
    sky: Color(0xFF48484A),
    skySoft: Color(0xFFF2F2F4),
    lilac: Color(0xFF48484A),
    lilacSoft: Color(0xFFF2F2F4),
    apricot: Color(0xFF48484A),
    apricotSoft: Color(0xFFF2F2F4),
    rose: Color(0xFF48484A),
    roseSoft: Color(0xFFF2F2F4),
    mint: Color(0xFF48484A),
    mintSoft: Color(0xFFF2F2F4),
  );

  @override
  StarPalette copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceHigh,
    Color? drawer,
    Color? border,
    Color? text,
    Color? muted,
    Color? faint,
    Color? lime,
    Color? limeSoft,
    Color? shimmer,
    Color? onLime,
    Color? limeFill,
    Color? onLimeFill,
    Color? userBubble,
    Color? userText,
    Color? danger,
    Color? dangerSoft,
    Color? warning,
    Color? warningSoft,
    Color? shadow,
    Color? cardShadow,
    Color? cardTop,
    Color? topGlow,
    Color? sky,
    Color? skySoft,
    Color? lilac,
    Color? lilacSoft,
    Color? apricot,
    Color? apricotSoft,
    Color? rose,
    Color? roseSoft,
    Color? mint,
    Color? mintSoft,
  }) {
    return StarPalette(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      drawer: drawer ?? this.drawer,
      border: border ?? this.border,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      faint: faint ?? this.faint,
      lime: lime ?? this.lime,
      limeSoft: limeSoft ?? this.limeSoft,
      shimmer: shimmer ?? this.shimmer,
      onLime: onLime ?? this.onLime,
      limeFill: limeFill ?? this.limeFill,
      onLimeFill: onLimeFill ?? this.onLimeFill,
      userBubble: userBubble ?? this.userBubble,
      userText: userText ?? this.userText,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      warning: warning ?? this.warning,
      warningSoft: warningSoft ?? this.warningSoft,
      shadow: shadow ?? this.shadow,
      cardShadow: cardShadow ?? this.cardShadow,
      cardTop: cardTop ?? this.cardTop,
      topGlow: topGlow ?? this.topGlow,
      sky: sky ?? this.sky,
      skySoft: skySoft ?? this.skySoft,
      lilac: lilac ?? this.lilac,
      lilacSoft: lilacSoft ?? this.lilacSoft,
      apricot: apricot ?? this.apricot,
      apricotSoft: apricotSoft ?? this.apricotSoft,
      rose: rose ?? this.rose,
      roseSoft: roseSoft ?? this.roseSoft,
      mint: mint ?? this.mint,
      mintSoft: mintSoft ?? this.mintSoft,
    );
  }

  @override
  StarPalette lerp(ThemeExtension<StarPalette>? other, double t) {
    if (other is! StarPalette) return this;
    return StarPalette(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      drawer: Color.lerp(drawer, other.drawer, t)!,
      border: Color.lerp(border, other.border, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      faint: Color.lerp(faint, other.faint, t)!,
      lime: Color.lerp(lime, other.lime, t)!,
      limeSoft: Color.lerp(limeSoft, other.limeSoft, t)!,
      shimmer: Color.lerp(shimmer, other.shimmer, t)!,
      onLime: Color.lerp(onLime, other.onLime, t)!,
      limeFill: Color.lerp(limeFill, other.limeFill, t)!,
      onLimeFill: Color.lerp(onLimeFill, other.onLimeFill, t)!,
      userBubble: Color.lerp(userBubble, other.userBubble, t)!,
      userText: Color.lerp(userText, other.userText, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      cardShadow: Color.lerp(cardShadow, other.cardShadow, t)!,
      cardTop: Color.lerp(cardTop, other.cardTop, t)!,
      topGlow: Color.lerp(topGlow, other.topGlow, t)!,
      sky: Color.lerp(sky, other.sky, t)!,
      skySoft: Color.lerp(skySoft, other.skySoft, t)!,
      lilac: Color.lerp(lilac, other.lilac, t)!,
      lilacSoft: Color.lerp(lilacSoft, other.lilacSoft, t)!,
      apricot: Color.lerp(apricot, other.apricot, t)!,
      apricotSoft: Color.lerp(apricotSoft, other.apricotSoft, t)!,
      rose: Color.lerp(rose, other.rose, t)!,
      roseSoft: Color.lerp(roseSoft, other.roseSoft, t)!,
      mint: Color.lerp(mint, other.mint, t)!,
      mintSoft: Color.lerp(mintSoft, other.mintSoft, t)!,
    );
  }
}

extension StarPaletteX on BuildContext {
  StarPalette get palette => Theme.of(this).extension<StarPalette>()!;
  TextTheme get textTheme => Theme.of(this).textTheme;
}

@immutable
class AccentTone {
  const AccentTone(this.color, this.soft);

  final Color color;
  final Color soft;
}

extension StarAccents on StarPalette {
  AccentTone get limeTone => AccentTone(lime, limeSoft);
  AccentTone get skyTone => AccentTone(sky, skySoft);
  AccentTone get lilacTone => AccentTone(lilac, lilacSoft);
  AccentTone get apricotTone => AccentTone(apricot, apricotSoft);
  AccentTone get roseTone => AccentTone(rose, roseSoft);
  AccentTone get mintTone => AccentTone(mint, mintSoft);

  List<AccentTone> get tones => [
    limeTone,
    skyTone,
    lilacTone,
    apricotTone,
    mintTone,
    roseTone,
  ];

  AccentTone toneAt(int index) => tones[index % tones.length];
}

ThemeMode themeModeFrom(String value) => switch (value) {
  'dark' => ThemeMode.dark,
  'system' => ThemeMode.system,
  _ => ThemeMode.light,
};

class AppTheme {
  static ThemeData dark() => _build(StarPalette.dark, Brightness.dark);
  static ThemeData light() => _build(StarPalette.light, Brightness.light);

  static ThemeData _build(StarPalette palette, Brightness brightness) {
    final base = ThemeData(
      brightness: brightness,
      useMaterial3: true,
      scaffoldBackgroundColor: palette.bg,
      canvasColor: palette.bg,
      splashFactory: InkSparkle.splashFactory,
    );
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: palette.lime,
      onPrimary: palette.onLime,
      primaryContainer: palette.limeSoft,
      onPrimaryContainer: palette.text,
      secondary: palette.lime,
      onSecondary: palette.onLime,
      error: palette.danger,
      onError: Colors.white,
      surface: palette.surface,
      onSurface: palette.text,
      surfaceContainerHighest: palette.surfaceHigh,
      outline: palette.border,
      outlineVariant: palette.border,
      shadow: palette.shadow,
      scrim: palette.shadow,
    );

    final body = TextStyle(
      color: palette.text,
      fontSize: 16,
      height: 1.62,
      letterSpacing: 0.1,
      fontFamilyFallback: const [
        'PingFang SC',
        'Noto Sans SC',
        'Microsoft YaHei',
        'sans-serif',
      ],
    );

    return base.copyWith(
      colorScheme: colorScheme,
      extensions: [palette],
      iconTheme: IconThemeData(
        color: palette.text,
        fill: 0,
        weight: 300,
        grade: 0,
        opticalSize: 24,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: StarPageTransitionsBuilder(),
          TargetPlatform.iOS: StarPageTransitionsBuilder(),
          TargetPlatform.macOS: StarPageTransitionsBuilder(),
          TargetPlatform.windows: StarPageTransitionsBuilder(),
          TargetPlatform.linux: StarPageTransitionsBuilder(),
        },
      ),
      textTheme: base.textTheme.copyWith(
        displaySmall: body.copyWith(
          fontSize: 32,
          height: 1.25,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.6,
        ),
        headlineSmall: body.copyWith(
          fontSize: 24,
          height: 1.3,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
        titleLarge: body.copyWith(
          fontSize: 20,
          height: 1.3,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        titleMedium: body.copyWith(
          fontSize: 16,
          height: 1.4,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: body,
        bodyMedium: body.copyWith(fontSize: 14.5, height: 1.65),
        bodySmall: body.copyWith(fontSize: 12.5, height: 1.55),
        labelLarge: body.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
        labelMedium: body.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
        labelSmall: body.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.border,
        thickness: 1,
        space: 1,
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: palette.drawer,
        scrimColor: Color(0x8A000000),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        modalBackgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        // Glass sheets adapt their tint to what is behind them; a heavy
        // black54 scrim would darken the glass and flatten its content.
        modalBarrierColor: Colors.black.withValues(alpha: 0.2),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXxl)),
        ),
        showDragHandle: false,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: brightness == Brightness.dark
            ? palette.surfaceHigh
            : palette.text,
        contentTextStyle: body.copyWith(
          fontSize: 12.5,
          color: brightness == Brightness.dark ? palette.text : Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        border: InputBorder.none,
        hintStyle: body.copyWith(color: palette.faint, fontSize: 15.5),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: palette.lime,
        selectionColor: palette.lime.withValues(alpha: 0.28),
        selectionHandleColor: palette.lime,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.lime,
        linearTrackColor: palette.limeSoft,
      ),
    );
  }
}

class StarPageTransitionsBuilder extends PageTransitionsBuilder {
  const StarPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: kEmphasisCurve,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.025),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
