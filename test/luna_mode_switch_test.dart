import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_mode_switch.dart';

Widget _host(Widget child) => MaterialApp(
  theme: buildLunaTheme(),
  home: Scaffold(backgroundColor: const Color(0xFFEEEBDE), body: Center(child: SizedBox(width: 96, height: 30, child: child))),
);

void main() {
  testWidgets('mode switch reports both directions and reflects selection', (
    tester,
  ) async {
    final changes = <bool>[];
    await tester.pumpWidget(
      _host(LunaModeSwitch(roleplay: false, onChanged: changes.add)),
    );
    expect(find.text('聊天'), findsOneWidget);
    expect(find.text('扮演'), findsOneWidget);

    await tester.tap(find.byKey(LunaModeSwitch.roleplayKey));
    await tester.pumpAndSettle();
    expect(changes, <bool>[true]);

    await tester.pumpWidget(
      _host(LunaModeSwitch(roleplay: true, onChanged: changes.add)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(LunaModeSwitch.chatKey));
    await tester.pumpAndSettle();
    expect(changes, <bool>[true, false]);
  });

  testWidgets('tapping the active segment is inert', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _host(LunaModeSwitch(roleplay: false, onChanged: (_) => calls++)),
    );
    await tester.tap(find.byKey(LunaModeSwitch.chatKey));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('disabled switch drops taps but keeps labels', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _host(
        LunaModeSwitch(
          roleplay: false,
          enabled: false,
          onChanged: (_) => calls++,
        ),
      ),
    );
    await tester.tap(find.byKey(LunaModeSwitch.roleplayKey));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.bySemanticsLabel('扮演'), findsOneWidget);
  });
}
