import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// ForYou's palette: warm paper, near-black ink and one coral accent.
///
/// The values are intentionally few. Everything that needs a tint derives it
/// from these (see [LunaColors.accentOnFill]) instead of introducing a new
/// literal, so re-theming stays a single-file change.
class LunaColors {
  const LunaColors._();

  /// True black is still used by shader fallbacks and full-screen photo view.
  static const Color pureBlack = Color(0xFF000000);

  /// Default canvas (settings, lists): warm chalk paper.
  static const int defaultBackgroundArgb = 0xFFEEEBDE;
  static const Color defaultBackground = Color(defaultBackgroundArgb);

  /// Chat canvas: a touch warmer than the settings canvas.
  static const int warmIvoryArgb = 0xFFF3EDE1;
  static const Color ivoryForeground = Color(0xFF2A241E);

  /// Primary ink on paper.
  static const Color primaryText = Color(0xFF1C1A17);
  static const Color pureWhite = Color(0xFFFFFFFF);

  /// ForYou coral. Kept below the WCAG black/white crossover luminance so
  /// [onFill] resolves to white and body text on the bubble stays at 4.8:1.
  static const int accentArgb = 0xFFC8433A;
  static const Color sakuraPink = Color(accentArgb);
  static const Color sakuraSelection = Color(0x45C8433A);

  /// Softer coral used for highlights, gradients and unread dots.
  static const Color coralSoft = Color(0xFFE86A5C);

  /// Paper surfaces (cards, sheets, the AI bubble).
  static const Color paper = Color(0xFFFFFBF1);
  static const Color paperBorder = Color(0x1F4A3A28);

  /// Muted copy that still clears 4.5:1 on [warmIvoryArgb].
  static const Color mutedInk = Color(0xFF6E6659);

  /// Night surfaces for the optional dark appearance.
  static const Color nightCanvas = Color(0xFF0B0B0B);
  static const Color nightCard = Color(0xFF17171A);

  static const int defaultUserBubbleArgb = 0xFFC8433A;
  static const int defaultAiBubbleArgb = 0xFFFFFBF1;
  static const Color userBubbleBorder = Color(0x14FFFFFF);
  static const Color aiBubbleBorder = Color(0x1F4A3A28);

  // The WCAG contrast ratios for black and white cross at this luminance.
  static bool isLight(Color fill) => fill.computeLuminance() >= 0.17913;

  static Color onFill(Color fill) => isLight(fill) ? pureBlack : pureWhite;

  static Color accentOnGlass(BuildContext context, Color accent) {
    final surface =
        LunaBackdropStyle.solidColorOf(context) ??
        Theme.of(context).colorScheme.surface;
    return accentOnFill(accent, surface);
  }

  static Color accentOnFill(Color accent, Color surface) {
    final luminance = surface.computeLuminance() + .05;
    bool readable(Color color) {
      final ink = color.computeLuminance() + .05;
      return (ink > luminance ? ink / luminance : luminance / ink) >= 4.5;
    }

    if (readable(accent)) return accent;
    final ink = onFill(surface);
    var low = 0.0;
    var high = 1.0;
    for (var i = 0; i < 8; i++) {
      final blend = (low + high) / 2;
      if (readable(Color.lerp(accent, ink, blend)!)) {
        high = blend;
      } else {
        low = blend;
      }
    }
    return Color.lerp(accent, ink, high)!;
  }

  static Color warningOnGlass(BuildContext context) =>
      accentOnGlass(context, Theme.of(context).colorScheme.error);

  static Color bubbleBorder(Color fill, {required bool isUser}) => isLight(fill)
      ? paperBorder
      : isUser
      ? userBubbleBorder
      : aiBubbleBorder;
}

/// Shared scale for primary navigation and the paper surfaces underneath it.
abstract final class LunaDesign {
  static const double pageInset = 16;
  static const double sectionGap = 16;
  static const double itemGap = 8;
  static const double cardRadius = 22;
  static const double rowIconSize = 20;
  static const double navigationButtonSize = 44;
  static const double ruleWidth = 0.8;

  static const pageTitle = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w600,
    height: 1.12,
    letterSpacing: -.4,
  );
  static const sectionTitle = TextStyle(
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w600,
  );
  static const rowTitle = TextStyle(
    fontSize: 16,
    height: 1.3,
    fontWeight: FontWeight.w600,
  );
  static const message = TextStyle(
    fontSize: 16,
    height: 1.42,
    letterSpacing: .15,
  );
  static const body = TextStyle(
    fontFamily: 'MiSans',
    fontSize: 14,
    height: 1.45,
  );
  static const caption = TextStyle(
    fontFamily: 'MiSans',
    fontSize: 12,
    height: 1.35,
  );
  static const micro = TextStyle(fontSize: 11, height: 1.2);

  /// Tint the top of the canvas without changing its configured base color.
  /// The fade ends well before the floating composer and navigation dock.
  static Color ambientLight(Color canvas) => LunaColors.isLight(canvas)
      ? Color.lerp(canvas, const Color(0xFFFFF9EE), .34)!
      : Color.lerp(canvas, const Color(0xFF61505F), .17)!;
}

/// Opaque paper for reading. Refractive surfaces are reserved for controls
/// floating above the content; they opt into glass separately.
class LunaPaperStyle {
  const LunaPaperStyle._({
    required this.fill,
    required this.border,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.shadow,
  });

  final Color fill;
  final Color border;
  final Color ink;
  final Color muted;
  final Color accent;
  final Color shadow;

  static LunaPaperStyle of(BuildContext context) {
    final canvas = LunaBackdropStyle.solidColorOf(context);
    final light = canvas != null && LunaColors.isLight(canvas);
    final fill = light
        ? Color.lerp(LunaColors.paper, canvas, .10)!
        : Color.lerp(
            LunaColors.nightCard,
            canvas ?? LunaColors.nightCard,
            .16,
          )!;
    return LunaPaperStyle._(
      fill: fill,
      border: light ? LunaColors.paperBorder : const Color(0x20FFFFFF),
      ink: light ? LunaColors.ivoryForeground : const Color(0xFFF2EFE9),
      muted: light ? LunaColors.mutedInk : const Color(0xFFB6AFA7),
      accent: LunaColors.accentOnFill(
        Theme.of(context).colorScheme.primary,
        fill,
      ),
      shadow: light ? const Color(0x0E4A3A28) : const Color(0x36000000),
    );
  }
}

enum LunaGlassTone {
  ambient(0.0),
  light(1.0),
  darkOverLight(-1.0);

  const LunaGlassTone(this.shaderValue);

  final double shaderValue;
}

class LunaBackdropStyle extends InheritedWidget {
  const LunaBackdropStyle({
    super.key,
    required this.solidColor,
    this.adaptiveGlass = true,
    this.scenic = false,
    required super.child,
  });

  final Color? solidColor;

  /// Opted-in surfaces use adaptive foregrounds. Existing fixed-light content
  /// needs a dark glass tint when displayed over a light canvas.
  final bool adaptiveGlass;
  final bool scenic;

  static bool scenicOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LunaBackdropStyle>()?.scenic ??
      false;

  static Color? solidColorOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<LunaBackdropStyle>()
      ?.solidColor;

  static LunaGlassTone glassToneOf(BuildContext context) {
    final style = context
        .dependOnInheritedWidgetOfExactType<LunaBackdropStyle>();
    final color = style?.solidColor;
    if (color == null || !LunaColors.isLight(color)) {
      return LunaGlassTone.ambient;
    }
    return style!.adaptiveGlass
        ? LunaGlassTone.light
        : LunaGlassTone.darkOverLight;
  }

  static Color glassForegroundOf(BuildContext context) =>
      glassToneOf(context) == LunaGlassTone.light
      ? LunaColors.ivoryForeground
      : LunaColors.pureWhite;

  static Color pageForegroundOf(BuildContext context) {
    final style = context
        .dependOnInheritedWidgetOfExactType<LunaBackdropStyle>();
    final color = style?.solidColor;
    if (color == null) {
      return style == null
          ? Theme.of(context).colorScheme.onSurface
          : LunaColors.pureWhite;
    }
    if (color.computeLuminance() >= 0.30) return LunaColors.ivoryForeground;
    return LunaColors.onFill(color);
  }

  /// True when the current page is light enough that system bars need dark
  /// icons (Android only draws one shared set of status/navigation icons).
  static bool lightChromeOf(BuildContext context) {
    final color = solidColorOf(context);
    return color != null && color.computeLuminance() >= 0.30;
  }

  @override
  bool updateShouldNotify(LunaBackdropStyle oldWidget) =>
      solidColor != oldWidget.solidColor ||
      adaptiveGlass != oldWidget.adaptiveGlass ||
      scenic != oldWidget.scenic;
}

const lunaDarkUiOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

final lunaLightUiOverlayStyle = lunaDarkUiOverlayStyle.copyWith(
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarIconBrightness: Brightness.dark,
);

void configureLunaSystemUi() {
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(lunaLightUiOverlayStyle);
}

/// Typography: MiSans carries the Chinese UI, Nunito the Latin wordmark.
/// Weights are limited to 400/500/600 so the bundled font payload stays small.
TextTheme buildLunaTextTheme({Color ink = LunaColors.primaryText}) {
  return TextTheme(
    displayLarge: TextStyle(fontFamily: 'Nunito', fontSize: 34, height: 1.1),
    displayMedium: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 30,
      height: 1.16,
      fontWeight: FontWeight.w600,
      letterSpacing: -.4,
      color: ink,
    ),
    headlineMedium: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 24,
      height: 1.2,
      fontWeight: FontWeight.w600,
      letterSpacing: -.2,
      color: ink,
    ),
    titleLarge: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 18,
      height: 1.28,
      fontWeight: FontWeight.w600,
      color: ink,
    ),
    titleMedium: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 16,
      height: 1.3,
      fontWeight: FontWeight.w500,
      color: ink,
    ),
    bodyLarge: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 16,
      height: 1.4,
      color: ink,
    ),
    bodyMedium: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 14.5,
      height: 1.45,
      color: ink,
    ),
    bodySmall: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 12.5,
      height: 1.4,
      color: LunaColors.mutedInk,
    ),
    labelLarge: TextStyle(
      fontFamily: 'MiSans',
      fontSize: 14,
      fontWeight: FontWeight.w500,
      letterSpacing: .1,
      color: ink,
    ),
  );
}

ThemeData buildLunaTheme({
  Color accentColor = LunaColors.sakuraPink,
  Brightness brightness = Brightness.light,
}) {
  final dark = brightness == Brightness.dark;
  final canvas = dark ? LunaColors.nightCanvas : LunaColors.defaultBackground;
  final ink = dark ? const Color(0xFFF2EFE9) : LunaColors.primaryText;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: accentColor,
        brightness: brightness,
      ).copyWith(
        surface: canvas,
        onSurface: ink,
        primary: accentColor,
        onPrimary: LunaColors.onFill(accentColor),
        secondary: dark ? const Color(0xFFFFAA99) : LunaColors.coralSoft,
        error: dark ? const Color(0xFFFFB4AB) : const Color(0xFFB3261E),
        outlineVariant: dark ? const Color(0x25FFFFFF) : LunaColors.paperBorder,
      );
  return ThemeData(
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'MiSans',
    scaffoldBackgroundColor: canvas,
    canvasColor: canvas,
    colorScheme: scheme,
    textTheme: buildLunaTextTheme(ink: ink).copyWith(
      bodySmall: LunaDesign.caption.copyWith(
        color: dark ? const Color(0xFFB6AFA7) : LunaColors.mutedInk,
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: accentColor,
      selectionColor: accentColor.withAlpha(0x45),
      selectionHandleColor: accentColor,
    ),
  );
}
