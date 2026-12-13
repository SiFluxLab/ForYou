import 'package:flutter/material.dart';
import 'package:foryou/widgets/foryou_weather_scene.dart';

/// Built-in ForYou portraits and the matching atmospheric palette slots.
/// Stable IDs keep the choice consistent after sorting, renaming and restart.
abstract final class ForYouRoleArt {
  static const builtInCardId = 'luna_default';
  static const skies = [
    Color(0xFFA6CBD5),
    Color(0xFFB7C0D2),
    Color(0xFFC3D9D5),
    Color(0xFF79B2D4),
  ];
  static const horizons = [
    Color(0xFFF7E2B4),
    Color(0xFFF5D3A6),
    Color(0xFFF0DFBB),
    Color(0xFFF4E3C8),
  ];

  /// Weather scene paired with each portrait palette slot, in shot order.
  ///
  /// The four slots follow the spring film's storyboard and reuse the same
  /// sky/horizon entries as the chat wash.
  static const weatherKinds = <ForYouWeatherKind>[
    ForYouWeatherKind.hillLake,
    ForYouWeatherKind.blossom,
    ForYouWeatherKind.petalWater,
    ForYouWeatherKind.swallowSky,
  ];

  /// Weather scene for a role or group scene id (the same fold as [paletteIndex]).
  static ForYouWeatherKind weatherKind(String sceneId) =>
      weatherKinds[paletteIndex(sceneId)];

  /// Chat reuses the deck's sky and horizon at a lower intensity. The canvas
  /// comes through at both ends, so the wallpaper and user's colors still lead.
  static LinearGradient chatAtmosphere(
    String sceneId,
    Color canvas, {
    required bool light,
    required bool wallpaper,
  }) {
    final slot = paletteIndex(sceneId);
    // The spring palette is far lighter than the old dusk one, so the wash
    // stays thinner: the wallpaper and the chat text still lead.
    final upper = wallpaper
        ? .13
        : light
        ? .20
        : .42;
    final center = wallpaper
        ? .07
        : light
        ? .12
        : .24;
    return LinearGradient(
      begin: const Alignment(-.38, -1),
      end: Alignment.bottomCenter,
      colors: [
        skies[slot].withValues(alpha: upper),
        horizons[slot].withValues(alpha: center),
        canvas.withValues(alpha: 0),
      ],
      stops: const [0, .43, .82],
    );
  }

  static const portraits = [
    'assets/portraits/apricot.webp',
    'assets/portraits/mist.webp',
    'assets/portraits/sage.webp',
    'assets/portraits/dusk.webp',
  ];

  static int paletteIndex(String cardId) {
    if (cardId == builtInCardId) return 0;
    // Fold all the bits before selecting a slot; UUID suffix patterns should
    // not determine nearly identical colors by their low bits alone.
    var hash = 0x811c9dc5;
    for (final byte in cardId.codeUnits) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }
    return (hash ^ (hash >> 11) ^ (hash >> 20)) % portraits.length;
  }

  static String portraitAsset(String cardId) => portraits[paletteIndex(cardId)];
}
