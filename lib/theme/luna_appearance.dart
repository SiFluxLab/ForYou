import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';

/// ForYou's shipped look: warm paper canvas, coral bubbles, paper replies.
///
/// These values mirror `AppearanceConfigDto::default()` in
/// `rust/src/api/provider_config/mod.rs`; change both together.
const lunaDefaultAppearance = AppearanceConfigDto(
  presetId: 'custom_colors',
  accentColor: LunaColors.accentArgb,
  chatBgColor: LunaColors.warmIvoryArgb,
  chatBgImagePath: '',
  settingsBgColor: LunaColors.defaultBackgroundArgb,
  settingsBgImagePath: '',
  userBubbleColor: LunaColors.defaultUserBubbleArgb,
  aiBubbleColor: LunaColors.defaultAiBubbleArgb,
);
