// Kelivo design tokens — generated from extracted source values.
// Pure const data (no Flutter imports) for use in star_bot_app.

class KelivoTokens {
  const KelivoTokens._();

  static const double spaceXxs = 4;
  static const double spaceXs = 8;
  static const double spaceSm = 12;
  static const double spaceMd = 16;
  static const double spaceLg = 20;

  static const double radiusCapsule = 28;
  static const double radiusChip = 16;
  static const double radiusSection = 12;
  static const double radiusSectionEmphasized = 18;
  static const double radiusComposer = 20;
  static const double radiusBubble = 16;
  static const double radiusSheet = 20;
  static const double radiusToast = 14;
  static const double radiusTile = 14;
  static const double radiusButton = 8;

  static const int animFast = 180;
  static const int animBase = 240;
  static const int animSlow = 320;
  static const int animPress = 200;
  static const int animExpand = 300;
  static const int animSheet = 220;

  static const double composerBlurSigma = 14;
  static const double composerLightOpacity = 0.8236;
  static const double composerDarkOpacity = 0.7396;

  /// ARGB values for the default palette (light / dark).
  static const Map<String, int> defaultLight = <String, int>{
    'primary': 0xFF4D5C92,
    'onPrimary': 0xFFFFFFFF,
    'primaryContainer': 0xFFDCE1FF,
    'onPrimaryContainer': 0xFF03174B,
    'secondary': 0xFF595D72,
    'onSecondary': 0xFFFFFFFF,
    'secondaryContainer': 0xFFDEE1F9,
    'onSecondaryContainer': 0xFF161B2C,
    'tertiary': 0xFF75546F,
    'onTertiary': 0xFFFFFFFF,
    'tertiaryContainer': 0xFFFFD7F6,
    'onTertiaryContainer': 0xFF2C122A,
    'error': 0xFFBB0947,
    'onError': 0xFFFFFFFF,
    'errorContainer': 0xFFFDDADE,
    'onErrorContainer': 0xFF400013,
    'surface': 0xFFF7F7F7,
    'onSurface': 0xFF202020,
    'onSurfaceVariant': 0xFF646464,
    'outline': 0x1A000000,
    'outlineVariant': 0xFF000000,
    'shadow': 0xFF000000,
    'scrim': 0xFF000000,
    'inverseSurface': 0xFF121213,
    'onInverseSurface': 0xFFF9F9F9,
    'inversePrimary': 0xFF4D5C92,
    'surfaceTint': 0xFF4D5C92,
  };

  static const Map<String, int> defaultDark = <String, int>{
    'primary': 0xFFB6C4FF,
    'onPrimary': 0xFF1D2D61,
    'primaryContainer': 0xFF354479,
    'onPrimaryContainer': 0xFFDCE1FF,
    'secondary': 0xFFC2C5DD,
    'onSecondary': 0xFF2B3042,
    'secondaryContainer': 0xFF424659,
    'onSecondaryContainer': 0xFFDEE1F9,
    'tertiary': 0xFFE3BADA,
    'onTertiary': 0xFF432740,
    'tertiaryContainer': 0xFF5B3D57,
    'onTertiaryContainer': 0xFFFFD7F6,
    'error': 0xFFFCB4BD,
    'onError': 0xFF670023,
    'errorContainer': 0xFF910034,
    'onErrorContainer': 0xFFFCB4BD,
    'surface': 0xFF121213,
    'onSurface': 0xFFF9F9F9,
    'onSurfaceVariant': 0xFFCECECE,
    'outline': 0x1A000000,
    'outlineVariant': 0xFFFFFFFF,
    'shadow': 0xFF000000,
    'scrim': 0xFF000000,
    'inverseSurface': 0xFFF7F7F7,
    'onInverseSurface': 0xFF202020,
    'inversePrimary': 0xFFB6C4FF,
    'surfaceTint': 0xFFB6C4FF,
  };

  static const List<Map<String, String>> palettes = <Map<String, String>>[
    {'id': 'default', 'zh': '默认', 'en': 'Default', 'lightPrimary': '#FF4D5C92', 'darkPrimary': '#FFB6C4FF'},
    {'id': 'blue', 'zh': '海霄蓝', 'en': 'Aether Blue', 'lightPrimary': '#FF3E5E98', 'darkPrimary': '#FFACC7FF'},
    {'id': 'green', 'zh': '竹影绿', 'en': 'Bamboo Green', 'lightPrimary': '#FF166C47', 'darkPrimary': '#FF87D7AA'},
    {'id': 'purple', 'zh': '暮紫韵', 'en': 'Twilight Purple', 'lightPrimary': '#FF5D5698', 'darkPrimary': '#FFC8BFFF'},
    {'id': 'yellow', 'zh': '琥珀金', 'en': 'Amber Gold', 'lightPrimary': '#FF855304', 'darkPrimary': '#FFFDB967'},
    {'id': 'smoky_rose', 'zh': '暮霭玫', 'en': 'Smoky Rose', 'lightPrimary': '#FF824E6C', 'darkPrimary': '#FFF5B3D6'},
    {'id': 'terracotta', 'zh': '陶砂红', 'en': 'Terracotta Clay', 'lightPrimary': '#FF8B4E3B', 'darkPrimary': '#FFFFB59E'},
    {'id': 'monochrome', 'zh': '纸墨灰', 'en': 'Frost Gray', 'lightPrimary': '#FF000000', 'darkPrimary': '#FFFFFFFF'},
    {'id': 'doc_theme', 'zh': '樱桃绿', 'en': 'Verdant Mint', 'lightPrimary': '#FF00B96B', 'darkPrimary': '#FF00B96B'},
  ];
}
