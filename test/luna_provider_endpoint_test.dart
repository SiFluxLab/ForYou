import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/src/rust/api/provider_config.dart';

void main() {
  test('full Gemini chat URLs resolve to the same text API base', () {
    const base = 'https://gemini.example/relay/v1beta';
    for (final operation in ['generateContent', 'streamGenerateContent']) {
      final endpoint = LunaRustBridge.validateEndpoint(
        protocol: ApiProtocol.gemini,
        rawBaseUrl: '$base/models/gemini-fixture:$operation/',
      );
      expect(endpoint.isValid, isTrue);
      expect(endpoint.normalizedBaseUrl, base);
      expect(endpoint.modelsEndpoint, '$base/models');
      expect(endpoint.chatEndpoint, '$base/models/{model}:generateContent');
    }
  });

  test('Gemini full URL normalization does not relax URL validation', () {
    const base = 'https://gemini.example/v1beta/models/fixture:generateContent';
    for (final suffix in ['?key=fixture', '#anchor']) {
      expect(
        LunaRustBridge.validateEndpoint(
          protocol: ApiProtocol.gemini,
          rawBaseUrl: '$base$suffix',
        ).isValid,
        isFalse,
      );
    }
  });
}
