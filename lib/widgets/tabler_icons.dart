import 'package:flutter/widgets.dart';

/// A small, curated slice of the bundled Tabler icon font (`assets/fonts`).
///
/// Luna's 64 hand-drawn glyphs stay for the product's own metaphors; Tabler
/// fills the utilitarian slots (account, gender, list rows) where a precise
/// 2px line icon reads better at 18-20dp.
abstract final class TablerIcons {
  static const String _family = 'Tabler';

  static const IconData user = IconData(0xEB4D, fontFamily: _family);
  static const IconData users = IconData(0xEBF2, fontFamily: _family);
  static const IconData genderBigender = IconData(0xF0E3, fontFamily: _family);
  static const IconData heart = IconData(0xEABE, fontFamily: _family);
  static const IconData sparkles = IconData(0xF6D7, fontFamily: _family);
  static const IconData palette = IconData(0xEB01, fontFamily: _family);
  static const IconData settings = IconData(0xEB20, fontFamily: _family);
  static const IconData message = IconData(0xEAEC, fontFamily: _family);
  static const IconData search = IconData(0xEB1C, fontFamily: _family);
  static const IconData plus = IconData(0xEB0B, fontFamily: _family);
  static const IconData chevronRight = IconData(0xEA61, fontFamily: _family);
  static const IconData arrowBackUp = IconData(0xEB77, fontFamily: _family);
  static const IconData key = IconData(0xEAC7, fontFamily: _family);
  static const IconData server = IconData(0xF07C, fontFamily: _family);
}
