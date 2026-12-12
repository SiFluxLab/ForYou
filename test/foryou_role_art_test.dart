import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/theme/foryou_role_art.dart';
import 'package:foryou/widgets/luna_character_avatar.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';

void main() {
  testWidgets(
    'the chat background reuses the role colors and can animate between them',
    (tester) async {
      final scene = ValueNotifier(ForYouRoleArt.builtInCardId);
      addTearDown(scene.dispose);
      final next = List.generate(
        32,
        (i) => 'test-$i',
      ).firstWhere((id) => ForYouRoleArt.paletteIndex(id) != 0);
      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<String>(
            valueListenable: scene,
            builder: (_, id, _) => LunaPageBackdrop(
              isChat: true,
              roleSceneId: id,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      final layer = find.byKey(LunaPageBackdrop.roleAtmosphereKey);
      LinearGradient gradient() =>
          (tester.widget<AnimatedContainer>(layer).decoration as BoxDecoration)
                  .gradient!
              as LinearGradient;
      expect(
        gradient().colors.first.toARGB32() & 0xffffff,
        ForYouRoleArt.skies.first.toARGB32() & 0xffffff,
      );
      scene.value = next;
      await tester.pumpAndSettle();
      expect(
        gradient().colors.first.toARGB32() & 0xffffff,
        ForYouRoleArt.skies[ForYouRoleArt.paletteIndex(next)].toARGB32() &
            0xffffff,
      );
      expect(
        tester.widget<AnimatedContainer>(layer).duration,
        greaterThan(Duration.zero),
      );
    },
  );

  testWidgets(
    'built-in role has a local portrait with no network or profile write',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: LunaCharacterAvatar(
              cardId: ForYouRoleArt.builtInCardId,
              displayName: '小满',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as ResizeImage;
      expect(
        (provider.imageProvider as AssetImage).assetName,
        'assets/portraits/apricot.webp',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the four stable palette slots all have bundled WebP data', (
    tester,
  ) async {
    final paths = {
      for (var i = 0; i < 100; i++) ForYouRoleArt.portraitAsset('test-role-$i'),
    };
    expect(paths, hasLength(4));
    for (final path in paths) {
      final bytes = await tester.runAsync(() => rootBundle.load(path));
      expect(bytes!.lengthInBytes, greaterThan(1024));
      expect(bytes.getUint32(8), 0x57454250); // WEBP
    }
  });
}
