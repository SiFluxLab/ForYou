import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/screens/customize_screen.dart';
import 'package:foryou/screens/image_model_screen.dart';
import 'package:foryou/screens/model_config_controls.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_model_config_paper.dart';

ModelCatalogEntry _model(String id, [String name = '']) => ModelCatalogEntry(
  id: id,
  displayName: name,
  ownedBy: 'fixture',
  isManual: false,
);

ModelPickerData _pickerData({
  String primary = '',
  List<ModelCatalogEntry> models = const [],
  bool fetching = false,
  String? message,
  bool failed = false,
}) => (
  primaryModel: primary,
  models: models,
  busy: fetching,
  fetching: fetching,
  refreshMessage: message,
  refreshFailed: failed,
);

Future<void> _onPhone(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(360, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(theme: buildLunaTheme(), home: screen));
  await tester.pumpAndSettle();
}

void _setPaperCanvas(Color color) {
  final appearance = LunaRustBridge.appearanceConfig;
  final previous = appearance.value;
  addTearDown(() => appearance.value = previous);
  appearance.value = AppearanceConfigDto(
    presetId: previous.presetId,
    accentColor: previous.accentColor,
    chatBgColor: previous.chatBgColor,
    chatBgImagePath: previous.chatBgImagePath,
    settingsBgColor: color.toARGB32(),
    settingsBgImagePath: '',
    userBubbleColor: previous.userBubbleColor,
    aiBubbleColor: previous.aiBubbleColor,
  );
}

void main() {
  for (final (size, scale, canvas) in [
    (const Size(300, 660), 1.8, LunaColors.defaultBackground),
    (const Size(1280, 900), 1.0, LunaColors.nightCanvas),
  ]) {
    testWidgets('model paper fits $size at ${scale}x on $canvas', (
      tester,
    ) async {
      _setPaperCanvas(canvas);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final card = LunaRustBridge.activeCharacterCard.id;
      final provider = LunaRustBridge.textModelFor(card);
      final saved = provider.value;
      addTearDown(() => provider.value = saved);
      final longId =
          'examples/${List.filled(4, 'long-model-identifier/').join()}v1';
      provider.value = ProviderConfigDto(
        protocol: ApiProtocol.openAiCompatible,
        baseUrl: 'https://saved.example/v1',
        primaryModel: longId,
        models: [_model(longId), _model('alternative', '另一个模型')],
        hasApiKey: false,
        apiKeyPreview: '',
        contextLength: 262144,
        contextThreshold: 209715,
        reasoningEffort: ReasoningEffort.off,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLunaTheme(
            brightness: LunaColors.isLight(canvas)
                ? Brightness.light
                : Brightness.dark,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: CustomizeScreen(cardId: card),
        ),
      );
      await tester.pumpAndSettle();
      final entry = find.byKey(CustomizeScreen.textModelEntryKey);
      final hubCard = find.ancestor(
        of: entry,
        matching: find.byType(LunaPaperCard),
      );
      expect(hubCard, findsOneWidget);
      expect(tester.getCenter(hubCard).dx, closeTo(size.width / 2, 1));
      expect(tester.getSize(hubCard).width, lessThan(size.width));
      final paper = LunaPaperStyle.of(tester.element(entry));
      expect(LunaColors.isLight(paper.fill), LunaColors.isLight(canvas));
      final modelSubtitle = tester.widget<Text>(find.text(longId));
      expect(modelSubtitle.style?.color, paper.muted);
      expect(modelSubtitle.maxLines, isNull);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byKey(CustomizeScreen.textScreenKey), findsOneWidget);
      final protocols = find.byWidgetPredicate(
        (widget) =>
            widget is ModelConfigSegment && widget.labels.contains('Anthropic'),
      );
      await tester.scrollUntilVisible(
        protocols,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(protocols);
      await tester.pumpAndSettle();
      final openAi = tester.getCenter(find.text('OpenAI'));
      final gemini = tester.getCenter(find.text('Gemini'));
      if (size.width < 400) {
        expect(gemini.dy, greaterThan(openAi.dy));
      } else {
        expect(gemini.dy, closeTo(openAi.dy, 1));
      }
      final url = tester.widget<TextField>(
        find.byKey(CustomizeScreen.baseUrlFieldKey),
      );
      expect(url.decoration?.focusedBorder, isA<OutlineInputBorder>());
      final picker = find.byKey(CustomizeScreen.primaryModelRowKey);
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .jumpTo(0);
      await tester.pumpAndSettle();
      expect(picker.hitTestable(), findsOneWidget);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(
        find.byKey(LunaModelPicker.searchKey).hitTestable(),
        findsOneWidget,
      );
      expect(find.byKey(LunaModelPicker.currentKey), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'full catalog scrolls while search, refresh and add remain visible',
    (tester) async {
      final models = [
        for (var i = 0; i < 80; i++)
          _model('catalog-$i', i == 79 ? 'Deep Match' : ''),
      ];
      final data = ValueNotifier(
        _pickerData(primary: 'unlisted-current', models: models),
      );
      addTearDown(data.dispose);
      await _onPhone(
        tester,
        LunaModelPicker(
          data: data,
          onFetch: () async {},
          onDelete: (_) {},
          onAdd: (_) {},
          manualTitle: '手动添加文本模型',
        ),
      );
      final search = find.byKey(LunaModelPicker.searchKey);
      final refresh = find.byKey(LunaModelPicker.fetchKey);
      final add = find.byKey(LunaModelPicker.addKey);
      expect(
        find.byType(Scrollable),
        findsExactly(2),
      ); // List and editable text.
      expect(
        tester.getTopLeft(find.text('unlisted-current')).dy,
        lessThan(tester.getTopLeft(find.text('catalog-0')).dy),
      );
      final searchY = tester.getTopLeft(search).dy;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -580));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(search).dy, searchY);
      expect(refresh.hitTestable(), findsOneWidget);
      expect(add.hitTestable(), findsOneWidget);
      await tester.enterText(search, 'deEP match');
      await tester.pumpAndSettle();
      expect(find.text('catalog-79'), findsOneWidget);
      expect(find.text('catalog-0'), findsNothing);
      expect(find.byKey(LunaModelPicker.currentKey), findsOneWidget);
      await tester.enterText(search, 'no-index');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的其他模型'), findsOneWidget);
      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(find.text('catalog-0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('catalog shows empty, refreshing and failed states in place', (
    tester,
  ) async {
    final response = Completer<void>();
    final data = ValueNotifier(_pickerData());
    addTearDown(data.dispose);
    await _onPhone(
      tester,
      LunaModelPicker(
        data: data,
        onFetch: () async {
          data.value = _pickerData(fetching: true);
          await response.future;
          data.value = _pickerData(message: '无法获取模型列表', failed: true);
        },
        onDelete: (_) {},
        onAdd: (_) {},
        manualTitle: '手动添加文本模型',
      ),
    );
    final refresh = find.byKey(LunaModelPicker.fetchKey);
    expect(find.textContaining('暂无模型'), findsOneWidget);
    await tester.tap(refresh);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('正在获取模型列表…'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(refresh).onPressed, isNull);
    response.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('无法获取模型列表'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(refresh).onPressed, isNotNull);
  });

  testWidgets(
    'image manual entry selects a draft and removal needs confirmation',
    (tester) async {
      final card = LunaRustBridge.activeCharacterCard.id;
      final notifier = LunaRustBridge.imageModelFor(card);
      final previous = notifier.value;
      addTearDown(() => notifier.value = previous);
      notifier.value = ImageProviderConfigDto(
        protocol: previous.protocol,
        baseUrl: previous.baseUrl,
        hasApiKey: previous.hasApiKey,
        apiKeyPreview: previous.apiKeyPreview,
        inheritsTextApiKey: previous.inheritsTextApiKey,
        primaryModel: '',
        models: const [],
        quality: previous.quality,
      );
      await _onPhone(tester, ImageModelConfigScreen(cardId: card));
      expect(
        find
            .byKey(ImageModelConfigScreen.testConnectionButtonKey)
            .hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(ImageModelConfigScreen.primaryModelRowKey));
      await tester.pumpAndSettle();
      expect(find.byKey(LunaModelPicker.panelKey), findsOneWidget);
      await tester.tap(find.byKey(LunaModelPicker.addKey));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(LunaModelPicker.manualIdKey),
        '  my/image  ',
      );
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(LunaModelPicker.currentKey),
          matching: find.text('my/image'),
        ),
        findsOneWidget,
      );
      expect(notifier.value.primaryModel, isEmpty);
      final remove = find.byTooltip('移除 my/image');
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.textContaining('同时清除当前模型选择'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(remove, findsOneWidget);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(find.byKey(LunaModelPicker.currentKey), findsNothing);
      expect(find.textContaining('暂无模型'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(LunaModelPicker.panelKey), findsNothing);
      expect(find.text('未选择模型'), findsOneWidget);
    },
  );

  testWidgets('text manual entry saves only to matching endpoint', (
    tester,
  ) async {
    final card = LunaRustBridge.activeCharacterCard.id;
    final provider = LunaRustBridge.textModelFor(card);
    final previous = provider.value;
    addTearDown(() => provider.value = previous);
    provider.value = const ProviderConfigDto(
      protocol: ApiProtocol.openAiCompatible,
      baseUrl: 'https://saved.example/v1',
      primaryModel: '',
      models: [],
      hasApiKey: false,
      apiKeyPreview: '',
      contextLength: 262144,
      contextThreshold: 209715,
      reasoningEffort: ReasoningEffort.off,
    );
    await _onPhone(tester, TextModelConfigScreen(cardId: card));
    final picker = find.byKey(CustomizeScreen.primaryModelRowKey);
    Future<void> addModel(String id) async {
      await tester.tap(find.byKey(LunaModelPicker.addKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(LunaModelPicker.manualIdKey), id);
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();
    }

    await tester.tap(picker);
    await tester.pumpAndSettle();
    await addModel('saved-model');
    expect(provider.value.models.single.isManual, isTrue);
    expect(provider.value.primaryModel, 'saved-model');
    await tester.tap(find.byKey(LunaModelPicker.backKey));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(CustomizeScreen.baseUrlFieldKey),
      'https://draft.example/v1',
    );
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await addModel('draft-model');
    expect(find.text('draft-model'), findsOneWidget);
    await tester.tap(find.text('draft-model'));
    await tester.pumpAndSettle();
    expect(find.byKey(LunaModelPicker.panelKey), findsNothing);
    expect(find.text('draft-model'), findsOneWidget);
    expect(provider.value.baseUrl, 'https://saved.example/v1');
    expect(provider.value.primaryModel, 'saved-model');
    expect(provider.value.models.single.id, 'saved-model');
  });

  testWidgets(
    'text connection result stays in overview and six effort options are described',
    (tester) async {
      final card = LunaRustBridge.activeCharacterCard.id;
      final result = LunaRustBridge.connectionTestFor(card);
      final previous = result.value;
      addTearDown(() => result.value = previous);
      result.value = const ConnectionTestResultDto(
        ok: false,
        statusCode: 401,
        latencyMs: 99,
        probedEndpoint: 'https://example.test/v1',
        message: '连接验证失败',
        detail: '请检查当前密钥',
      );
      await _onPhone(tester, TextModelConfigScreen(cardId: card));
      final overview = find.byType(ModelConfigOverview);
      expect(
        find.byKey(CustomizeScreen.testConnectionButtonKey).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.descendant(of: overview, matching: find.textContaining('请检查当前密钥')),
        findsOneWidget,
      );
      final effort = find.byKey(CustomizeScreen.reasoningEffortKey);
      await tester.scrollUntilVisible(
        effort,
        170,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(effort), alignment: .45);
      await tester.tap(effort);
      await tester.pumpAndSettle();
      final dialog = find.byType(ModelPaperDialog);
      final rows = find.descendant(
        of: dialog,
        matching: find.byType(ModelPaperRow),
      );
      expect(rows, findsExactly(6));
      for (final option in tester.widgetList<ModelPaperRow>(rows)) {
        expect(option.subtitle, isNotEmpty);
      }
      expect(
        tester.widgetList<ModelPaperRow>(rows).where((row) => row.selected),
        hasLength(1),
      );
      final cancel = find.text('取消');
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(find.byType(ModelConfigSegment), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
