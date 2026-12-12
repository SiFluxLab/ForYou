import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/services/luna_chat_storage.dart';
import 'package:foryou/widgets/foryou_weather_scene.dart';

import 'support/private_chat_fixture.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() {
    // Most widget tests settle finite transitions; dedicated weather tests
    // explicitly enable the ambient clock when asserting lifecycle behavior.
    ForYouWeatherScene.debugDisableAutomaticMotion = true;
    LunaChatStorage.openPrivateChatForTest = (path) async =>
        privateChatFixture(path);
  });
  tearDown(resetPrivateChatFixtures);
  await testMain();
}
