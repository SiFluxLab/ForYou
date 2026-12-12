import 'package:flutter/material.dart';

/// Built-in ForYou portraits and the matching atmospheric palette slots.
/// Stable IDs keep the choice consistent after sorting, renaming and restart.
abstract final class ForYouRoleArt {
  static const builtInCardId = 'luna_default';
  static const skies = [
    Color(0xFF653C35),
    Color(0xFF2D4465),
    Color(0xFF34564B),
    Color(0xFF52415E),
  ];
  static const horizons = [
    Color(0xFFC28066),
    Color(0xFF7896B3),
    Color(0xFF87A58D),
    Color(0xFF9D7D9F),
  ];

  /// Chat reuses the deck's sky and horizon at a lower intensity. The canvas
  /// comes through at both ends, so the wallpaper and user's colors still lead.
  static LinearGradient chatAtmosphere(
    String sceneId,
    Color canvas, {
    required bool light,
    required bool wallpaper,
  }) {
    final slot = paletteIndex(sceneId);
    final upper = wallpaper
        ? .16
        : light
        ? .24
        : .55;
    final center = wallpaper
        ? .09
        : light
        ? .16
        : .30;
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

  static const _portraits = [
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
    return (hash ^ (hash >> 11) ^ (hash >> 20)) % _portraits.length;
  }

  static String portraitAsset(String cardId) =>
      _portraits[paletteIndex(cardId)];
}
