import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android JNI names and R8 rules follow the Kotlin package', () {
    const kotlinDir = 'android/app/src/main/kotlin/com/foryou/app';
    final keep = File('android/app/proguard-rules.pro').readAsStringSync();
    for (final (className, rustPath) in [
      ('LunaNativeBridge', 'rust/src/jni_bridge.rs'),
      ('ProviderVpnObserver', 'rust/src/provider_endpoint.rs'),
    ]) {
      final kotlin = File('$kotlinDir/$className.kt').readAsStringSync();
      final rust = File(rustPath).readAsStringSync();
      final package = RegExp(
        r'^package ([\w.]+)$',
        multiLine: true,
      ).firstMatch(kotlin)!.group(1)!;
      final methods = RegExp(r'private external fun (\w+)\(')
          .allMatches(kotlin)
          .map((match) => match.group(1)!)
          .toSet();
      final rustSymbols = RegExp('fn (Java_\\w+_${className}_\\w+)\\(')
          .allMatches(rust)
          .map((match) => match.group(1)!)
          .toSet();

      expect(methods, isNotEmpty);
      expect(rustSymbols, {
        for (final method in methods)
          'Java_${package.replaceAll('.', '_')}_${className}_$method',
      });
      expect(keep, contains('-keep class $package.$className { *; }'));
    }
  });
}
