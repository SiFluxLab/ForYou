import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/screens/model_config_controls.dart';
import 'package:foryou/screens/image_model_screen.dart';
import 'package:foryou/services/luna_model_keys.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/liquid_glass_surface.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/luna_model_key_island.dart';
import 'package:foryou/widgets/luna_page_route.dart';

/// Opens the text and image model settings for one character card.
class CustomizeScreen extends StatefulWidget {
  const CustomizeScreen({super.key, this.cardId});

  final String? cardId;

  static const Key screenKey = Key('luna_customize_screen');
  static const Key backButtonKey = Key('luna_customize_back');
  static const Key textModelEntryKey = Key('luna_customize_text_model_entry');
  static const Key imageModelEntryKey = Key('luna_customize_image_model_entry');
  static const Key textScreenKey = Key('luna_text_model_screen');
  static const Key textBackButtonKey = Key('luna_text_model_back');

  static const Key saveButtonKey = Key('luna_customize_save');
  static const Key baseUrlFieldKey = Key('luna_customize_base_url');
  static const Key apiKeyFieldKey = Key('luna_customize_api_key');
  static const Key fetchModelsButtonKey = Key('luna_customize_fetch_models');
  static const Key testConnectionButtonKey = Key('luna_customize_test_conn');
  static const Key primaryModelRowKey = Key('luna_customize_primary_model');
  static const Key reasoningEffortKey = Key('luna_customize_reasoning_effort');
  static const Key contextLengthFieldKey = Key('luna_customize_context_length');
  static const Key contextThresholdFieldKey = Key(
    'luna_customize_context_threshold',
  );

  static const List<({String label, int tokens})> contextPresets =
      <({String label, int tokens})>[
        (label: '128K', tokens: 131072),
        (label: '256K', tokens: 262144),
        (label: '512K', tokens: 524288),
        (label: '1M', tokens: 1048576),
      ];

  static const List<ReasoningEffort> reasoningEfforts = <ReasoningEffort>[
    ReasoningEffort.off,
    ReasoningEffort.low,
    ReasoningEffort.medium,
    ReasoningEffort.high,
    ReasoningEffort.xHigh,
    ReasoningEffort.max,
  ];

  @override
  State<CustomizeScreen> createState() => _CustomizeHubState();
}

class _CustomizeHubState extends State<CustomizeScreen> {
  late final _cardId = widget.cardId ?? LunaRustBridge.activeCharacterCard.id;
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _push(Widget page) {
    HapticFeedback.selectionClick();
    Navigator.of(context)
        .push<void>(LunaGlassPageRoute<void>(builder: (_) => page));
  }

  Widget _modelEntry({
    required Key key,
    required String title,
    required String model,
    required Widget Function(Color) icon,
    required Widget page,
    required double rimAngle,
    required double rimSpread,
  }) => LiquidGlassCard(
    borderRadius: 26.0,
    rimIntensity: 0.62,
    frostStrength: 0.38,
    rimAngleRad: rimAngle,
    rimSpread: rimSpread,
    child: LunaSettingsRow(
      rowKey: key,
      icon: icon,
      title: title,
      trailingText: model.isEmpty ? '未配置' : model,
      verticalPadding: 18,
      onTap: () => _push(page),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ProviderConfigDto>(
      valueListenable: LunaRustBridge.textModelFor(_cardId),
      builder: (BuildContext context, ProviderConfigDto textCfg, _) {
        return ValueListenableBuilder<ImageProviderConfigDto>(
          valueListenable: LunaRustBridge.imageModelFor(_cardId),
          builder: (BuildContext context, ImageProviderConfigDto imageCfg, _) {
            return LunaSettingsPage(
              adaptiveGlass: true,
              screenKey: CustomizeScreen.screenKey,
              controller: _scrollController,
              header: LunaGlassPageHeader(
                title: '模型',
                backButtonKey: CustomizeScreen.backButtonKey,
                backRimAngleRad: -0.28,
                onBack: () => Navigator.of(context).maybePop(),
              ),
              buildChildren: (context) => [
                _modelEntry(
                  key: CustomizeScreen.textModelEntryKey,
                  title: '文本模型',
                  model: textCfg.primaryModel,
                  icon: (color) => LunaGlyph.customize(size: 20, color: color),
                  page: TextModelConfigScreen(cardId: _cardId),
                  rimAngle: -0.36,
                  rimSpread: -0.04,
                ),
                const SizedBox(height: 16.0),
                _modelEntry(
                  key: CustomizeScreen.imageModelEntryKey,
                  title: '生图模型',
                  model: imageCfg.primaryModel,
                  icon: (color) => LunaGlyph.photo(size: 20, color: color),
                  page: ImageModelConfigScreen(cardId: _cardId),
                  rimAngle: 0.32,
                  rimSpread: 0.04,
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Per-character text model configuration.
class TextModelConfigScreen extends StatefulWidget {
  const TextModelConfigScreen({super.key, this.cardId});

  final String? cardId;

  @override
  State<TextModelConfigScreen> createState() => _CustomizeScreenState();
}

class _CustomizeScreenState extends State<TextModelConfigScreen>
    with ModelPickerState<TextModelConfigScreen> {
  final ScrollController _scrollController = ScrollController();
  late final _cardId = widget.cardId ?? LunaRustBridge.activeCharacterCard.id;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _contextLengthController;
  late final TextEditingController _contextThresholdController;

  late ApiProtocol _protocol;
  late String _primaryModel;
  late List<ModelCatalogEntry> _models;
  late int _contextLength;
  late int _contextThreshold;
  late ReasoningEffort _reasoningEffort;
  bool _thresholdFollows80Percent = true;
  bool _syncingContextControllers = false;
  bool _isSaving = false;
  bool _isFetchingModels = false;
  bool _isTestingConnection = false;
  bool _dirty = false;
  String? _refreshMessage;
  bool _refreshFailed = false;

  bool get _busy => _isSaving || _isFetchingModels || _isTestingConnection;

  @override
  ModelPickerData get modelPickerData => (
    primaryModel: _primaryModel,
    models: _models,
    busy: _busy,
    fetching: _isFetchingModels,
    refreshMessage: _refreshMessage,
    refreshFailed: _refreshFailed,
  );

  late EndpointValidationDto _endpointCheck;

  @override
  void initState() {
    super.initState();
    final ProviderConfigDto initial = LunaRustBridge.textModelFor(_cardId)
        .value;
    _protocol = initial.protocol;
    _primaryModel = initial.primaryModel;
    _models = List<ModelCatalogEntry>.from(initial.models);
    _contextLength = initial.contextLength;
    _contextThreshold = initial.contextThreshold;
    _reasoningEffort = initial.reasoningEffort;
    final int expected80 = (_contextLength * 80) ~/ 100;
    _thresholdFollows80Percent = (_contextThreshold - expected80).abs() <= 4;
    LunaRustBridge.connectionTestFor(_cardId)
        .addListener(_connectionTestChanged);

    _baseUrlController = TextEditingController(text: initial.baseUrl)
      ..addListener(_handleBaseUrlChanged);
    _apiKeyController = TextEditingController();
    _contextLengthController = TextEditingController(
      text: _contextLength.toString(),
    )..addListener(_handleContextLengthTyped);
    _contextThresholdController = TextEditingController(
      text: _contextThreshold.toString(),
    )..addListener(_handleContextThresholdTyped);

    _endpointCheck = _validateBaseUrl();
  }

  @override
  void dispose() {
    dismissLunaToast();
    _scrollController.dispose();
    _baseUrlController
      ..removeListener(_handleBaseUrlChanged)
      ..dispose();
    _apiKeyController.dispose();
    LunaRustBridge.connectionTestFor(_cardId)
        .removeListener(_connectionTestChanged);
    _contextLengthController
      ..removeListener(_handleContextLengthTyped)
      ..dispose();
    _contextThresholdController
      ..removeListener(_handleContextThresholdTyped)
      ..dispose();
    super.dispose();
  }

  void _haptic() => HapticFeedback.selectionClick();

  void _connectionTestChanged() => setState(() {});

  EndpointValidationDto _validateBaseUrl() => validateModelEndpoint(
    _protocol,
    _baseUrlController,
    LunaRustBridge.validateEndpoint,
  );

  void _handleBaseUrlChanged() {
    final EndpointValidationDto next = _validateBaseUrl();
    setState(() {
      _endpointCheck = next;
      _dirty = true;
    });
  }

  void _handleContextLengthTyped() {
    if (_syncingContextControllers) return;
    final int? parsed = int.tryParse(_contextLengthController.text.trim());
    if (parsed == null || parsed <= 0) return;
    final int clampedLen = parsed.clamp(4096, 4194304);
    final int nextThreshold = _thresholdFollows80Percent
        ? (clampedLen * 80) ~/ 100
        : _contextThreshold.clamp(1024, clampedLen);
    setState(() {
      _contextLength = clampedLen;
      _contextThreshold = nextThreshold;
      _dirty = true;
    });
    _syncingContextControllers = true;
    _contextThresholdController.text = nextThreshold.toString();
    _syncingContextControllers = false;
  }

  void _handleContextThresholdTyped() {
    if (_syncingContextControllers) return;
    final int? parsed = int.tryParse(_contextThresholdController.text.trim());
    if (parsed == null || parsed <= 0) return;
    final int clamped = parsed.clamp(1024, _contextLength);
    final int expected80 = (_contextLength * 80) ~/ 100;
    setState(() {
      _contextThreshold = clamped;
      _thresholdFollows80Percent = (clamped - expected80).abs() <= 4;
      _dirty = true;
    });
  }

  void _selectContextPreset(int tokens) {
    _haptic();
    final int nextThreshold = _thresholdFollows80Percent
        ? (tokens * 80) ~/ 100
        : _contextThreshold.clamp(1024, tokens);
    _syncingContextControllers = true;
    _contextLengthController.text = tokens.toString();
    _contextThresholdController.text = nextThreshold.toString();
    _syncingContextControllers = false;
    setState(() {
      _contextLength = tokens;
      _contextThreshold = nextThreshold;
      _dirty = true;
    });
  }

  void _resetThresholdTo80Percent() {
    _haptic();
    final int nextThreshold = (_contextLength * 80) ~/ 100;
    _syncingContextControllers = true;
    _contextThresholdController.text = nextThreshold.toString();
    _syncingContextControllers = false;
    setState(() {
      _contextThreshold = nextThreshold;
      _thresholdFollows80Percent = true;
      _dirty = true;
    });
  }

  int get _thresholdPercent => _contextLength > 0
      ? ((_contextThreshold * 100) / _contextLength).round()
      : 80;

  void _selectProtocol(ApiProtocol nextProtocol) => selectModelProtocol(
    current: _protocol,
    next: nextProtocol,
    controller: _baseUrlController,
    defaultUrl: LunaRustBridge.protocolDefaultBaseUrl,
    onSelect: (protocol) => setState(() => _protocol = protocol),
    revalidate: _handleBaseUrlChanged,
  );

  bool get _matchesSavedEndpoint {
    final saved = LunaRustBridge.textModelFor(_cardId).value;
    return _endpointCheck.isValid &&
        saved.protocol == _protocol &&
        saved.baseUrl == _endpointCheck.normalizedBaseUrl;
  }

  EndpointValidationDto? _validatedEndpoint() {
    final check = _validateBaseUrl();
    return confirmModelEndpoint(
          context,
          check,
          onInvalid: () => setState(() => _endpointCheck = check),
        )
        ? check
        : null;
  }

  Future<bool> _persistCurrentConfig({
    bool showToast = true,
    EndpointValidationDto? validatedEndpoint,
  }) async {
    if (_isSaving) return false;
    final check = validatedEndpoint ?? _validatedEndpoint();
    if (check == null) return false;

    updateModelState(() => _isSaving = true);
    try {
      final String enteredKey = _apiKeyController.text.trim();
      final ProviderConfigDto saved = await LunaRustBridge.saveCustomizeConfig(
        cardId: _cardId,
        protocol: _protocol,
        baseUrl: check.normalizedBaseUrl,
        primaryModel: _primaryModel,
        models: _models,
        contextLength: _contextLength,
        contextThreshold: _contextThreshold,
        reasoningEffort: _reasoningEffort,
        newApiKey: enteredKey.isNotEmpty ? enteredKey : null,
      );
      if (!mounted) return false;
      _apiKeyController.clear();
      if (_baseUrlController.text.trim() != saved.baseUrl) {
        _baseUrlController.text = saved.baseUrl;
      }
      _syncingContextControllers = true;
      _contextLengthController.text = saved.contextLength.toString();
      _contextThresholdController.text = saved.contextThreshold.toString();
      _syncingContextControllers = false;
      updateModelState(() {
        _protocol = saved.protocol;
        _primaryModel = saved.primaryModel;
        _models = List<ModelCatalogEntry>.from(saved.models);
        _contextLength = saved.contextLength;
        _contextThreshold = saved.contextThreshold;
        _reasoningEffort = saved.reasoningEffort;
        _dirty = false;
        _endpointCheck = LunaRustBridge.validateEndpoint(
          protocol: _protocol,
          rawBaseUrl: saved.baseUrl,
        );
      });
      if (showToast) {
        showLunaToast(context, '已保存');
      }
      return true;
    } catch (error) {
      if (mounted) {
        showLunaToast(context, '$error', isError: true);
      }
      return false;
    } finally {
      if (mounted) {
        updateModelState(() => _isSaving = false);
      }
    }
  }

  ({
    ApiProtocol protocol,
    String baseUrl,
    bool savedEndpoint,
    String? overrideKey,
    Future<bool>? pendingSave,
  })?
  _prepareEndpointRequest() {
    _haptic();
    FocusManager.instance.primaryFocus?.unfocus();
    final check = _validatedEndpoint();
    if (check == null) return null;

    final protocol = _protocol;
    final savedEndpoint = _matchesSavedEndpoint;
    final enteredKey = _apiKeyController.text.trim();
    return (
      protocol: protocol,
      baseUrl: check.normalizedBaseUrl,
      savedEndpoint: savedEndpoint,
      overrideKey: savedEndpoint ? null : enteredKey,
      pendingSave: savedEndpoint && (enteredKey.isNotEmpty || _dirty)
          ? _persistCurrentConfig(showToast: false, validatedEndpoint: check)
          : null,
    );
  }

  Future<void> _handleFetchModels({bool fromPicker = false}) async {
    if (_isFetchingModels || _isSaving) return;
    final request = _prepareEndpointRequest();
    if (request == null) {
      updateModelState(() {
        _refreshMessage = _endpointCheck.errorMessage;
        _refreshFailed = true;
      });
      return;
    }
    final (:protocol, :baseUrl, :savedEndpoint, :overrideKey, :pendingSave) =
        request;
    var openAfterFetch = false;
    updateModelState(() {
      _isFetchingModels = true;
      _refreshMessage = null;
    });
    try {
      if (pendingSave != null && (!await pendingSave || !mounted)) return;
      final FetchModelsResultDto result = await LunaRustBridge.fetchModels(
        cardId: _cardId,
        protocol: protocol,
        baseUrl: baseUrl,
        apiKeyOverride: overrideKey,
      );
      if (!mounted ||
          _protocol != protocol ||
          _endpointCheck.normalizedBaseUrl != baseUrl) {
        return;
      }
      updateModelState(() {
        _refreshMessage = result.message;
        _refreshFailed = !result.ok;
      });
      if (result.ok) {
        updateModelState(() {
          _models = mergeModelCatalog(
            _models,
            result.models,
            preferManual: false,
          );
          if (_primaryModel.isEmpty && result.primaryModel.isNotEmpty) {
            _primaryModel = result.primaryModel;
          }
          _dirty |= !savedEndpoint;
        });
        openAfterFetch = !fromPicker && _models.isNotEmpty;
      }
      if (!fromPicker) {
        showLunaToast(context, result.message, isError: !result.ok);
      }
    } finally {
      if (mounted) {
        updateModelState(() => _isFetchingModels = false);
        if (openAfterFetch && (ModalRoute.of(context)?.isCurrent ?? false)) {
          _openModelPicker();
        }
      }
    }
  }

  Future<void> _handleTestConnection() async {
    if (_isTestingConnection || _isSaving) return;
    final request = _prepareEndpointRequest();
    if (request == null) return;
    final (:protocol, :baseUrl, savedEndpoint: _, :overrideKey, :pendingSave) =
        request;
    updateModelState(() => _isTestingConnection = true);
    try {
      if (pendingSave != null && (!await pendingSave || !mounted)) return;
      await LunaRustBridge.testConnection(
        cardId: _cardId,
        protocol: protocol,
        baseUrl: baseUrl,
        primaryModel: _primaryModel,
        apiKeyOverride: overrideKey,
      );
    } finally {
      if (mounted) {
        updateModelState(() => _isTestingConnection = false);
      }
    }
  }

  Future<void> _selectReasoningEffort(ReasoningEffort next) async {
    if (_reasoningEffort == next) return;
    _haptic();
    updateModelState(() {
      _reasoningEffort = next;
      _dirty = true;
    });
    if (_matchesSavedEndpoint) {
      await _persistCurrentConfig(showToast: false);
    }
  }

  Future<void> _selectPrimaryModel(String modelId) async {
    _haptic();
    if (_primaryModel == modelId) return;
    updateModelState(() {
      _primaryModel = modelId;
      _dirty = true;
    });
    if (_matchesSavedEndpoint) await _persistCurrentConfig(showToast: false);
  }

  Future<void> _deleteCatalogModel(String modelId) async {
    _haptic();
    updateModelState(() {
      _models = _models.where((model) => model.id != modelId).toList();
      if (_primaryModel == modelId) _primaryModel = '';
      _dirty = true;
    });
    if (_matchesSavedEndpoint) await _persistCurrentConfig(showToast: false);
  }

  void _openModelPicker() => openModelPicker(
    onFetch: () => _handleFetchModels(fromPicker: true),
    onSelect: _selectPrimaryModel,
    onDelete: _deleteCatalogModel,
    onAdd: _addManualModel,
    manualTitle: '手动添加文本模型',
  );

  Future<void> _addManualModel(String modelId) async {
    if (_busy) return;
    if (RegExp(r'[\s\x00-\x1f\x7f-\x9f]', unicode: true).hasMatch(modelId)) {
      showLunaToast(context, '模型 ID 不能包含空格或控制字符', isError: true);
      return;
    }
    if (utf8.encode(modelId).length > 160) {
      showLunaToast(context, '模型 ID 最多 160 字节', isError: true);
      return;
    }
    _haptic();
    if (_matchesSavedEndpoint) {
      // The manual catalog action targets only the already saved endpoint. It
      // must not implicitly save unrelated pending edits or a typed API key.
      updateModelState(() => _isSaving = true);
      try {
        final saved = await LunaRustBridge.addManualCatalogModel(
          cardId: _cardId,
          modelId: modelId,
          setAsPrimary: _primaryModel.isEmpty,
        );
        if (!mounted) return;
        final entry = saved.models
            .where((entry) => entry.id == modelId)
            .firstOrNull;
        if (entry == null) return;
        updateModelState(() {
          _models = [entry, ..._models.where((entry) => entry.id != modelId)];
          if (_primaryModel.isEmpty) _primaryModel = saved.primaryModel;
        });
      } catch (error) {
        if (mounted) showLunaToast(context, '无法添加模型：$error', isError: true);
      } finally {
        if (mounted) updateModelState(() => _isSaving = false);
      }
      return;
    }
    updateModelState(() {
      if (!_models.any((entry) => entry.id == modelId)) {
        _models = [
          ModelCatalogEntry(
            id: modelId,
            displayName: modelId,
            ownedBy: '手动添加',
            isManual: true,
          ),
          ..._models,
        ];
      }
      if (_primaryModel.isEmpty) _primaryModel = modelId;
      _dirty = true;
    });
  }

  static String _shortProtocolName(ApiProtocol protocol) => switch (protocol) {
    ApiProtocol.openAiCompatible => 'OpenAI',
    ApiProtocol.anthropic => 'Anthropic',
    ApiProtocol.gemini => 'Gemini',
  };

  static String _reasoningDescription(ReasoningEffort effort) =>
      switch (effort) {
        ReasoningEffort.off => '不主动请求额外的推理强度。',
        ReasoningEffort.low => '轻量推理，适合简单问题与快速回复。',
        ReasoningEffort.medium => '兼顾推理深度和响应速度。',
        ReasoningEffort.high => '适合复杂问题，可能需要更长时间。',
        ReasoningEffort.xHigh => '投入更多推理资源，适合困难任务。',
        ReasoningEffort.max => '请求最高推理强度，可能最慢或消耗更多配额。',
      };

  Future<void> _chooseReasoningEffort() async {
    _haptic();
    FocusManager.instance.primaryFocus?.unfocus();
    final next = await showLunaGlassPopup<ReasoningEffort>(
      context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('思考强度'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('实际支持的档位和效果取决于模型与接口。'),
            const SizedBox(height: 8),
            for (final effort in CustomizeScreen.reasoningEfforts)
              ListTile(
                key: ValueKey('reasoning_${effort.name}'),
                contentPadding: EdgeInsets.zero,
                selected: effort == _reasoningEffort,
                title: Text(LunaRustBridge.reasoningEffortLabel(effort)),
                subtitle: Text(_reasoningDescription(effort)),
                trailing: effort == _reasoningEffort
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, effort),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (mounted && !_busy && next != null) await _selectReasoningEffort(next);
  }

  Widget _advancedSettings(BuildContext context, Color accent) {
    final paper = LunaPaperStyle.of(context);
    return LunaPaperCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text('高级设置', style: TextStyle(color: paper.muted, fontSize: 13)),
          InkWell(
            key: CustomizeScreen.reasoningEffortKey,
            onTap: _busy ? null : _chooseReasoningEffort,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        const ModelConfigLabel('思考强度'),
                        Text(
                          LunaRustBridge.reasoningEffortLabel(_reasoningEffort),
                          style: TextStyle(
                            color: paper.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _reasoningDescription(_reasoningEffort),
                          style: TextStyle(color: paper.muted),
                        ),
                      ],
                    ),
                  ),
                  LunaGlyph.chevronRight(color: paper.muted, size: 16),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: paper.border),
          const ModelConfigLabel('上下文长度'),
          Text('模型可用的上下文容量（tokens）。', style: TextStyle(color: paper.muted)),
          ModelConfigSegment(
            labels: CustomizeScreen.contextPresets
                .map((preset) => preset.label)
                .toList(growable: false),
            selectedIndex: CustomizeScreen.contextPresets.indexWhere(
              (preset) => preset.tokens == _contextLength,
            ),
            accent: accent,
            onSelected: (index) => _selectContextPreset(
              CustomizeScreen.contextPresets[index].tokens,
            ),
          ),
          ModelConfigField(
            fieldKey: CustomizeScreen.contextLengthFieldKey,
            controller: _contextLengthController,
            semanticsLabel: '上下文长度',
            hint: '262144',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          Divider(height: 1, color: paper.border),
          const ModelConfigLabel('上下文阈值'),
          Text('达到该 token 数后触发上下文压缩。', style: TextStyle(color: paper.muted)),
          ModelConfigField(
            fieldKey: CustomizeScreen.contextThresholdFieldKey,
            controller: _contextThresholdController,
            semanticsLabel: '上下文阈值',
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$_thresholdPercent%',
                style: TextStyle(color: paper.ink, fontWeight: FontWeight.w600),
              ),
              TextButton(
                onPressed: _resetThresholdTo80Percent,
                child: Text(_thresholdFollows80Percent ? '自动跟随' : '恢复为 80%'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppearanceConfigDto>(
        valueListenable: LunaRustBridge.appearanceConfig,
        builder: (context, appearance, _) {
          final accent = Color(appearance.accentColor);
          return LunaSettingsPage(
            adaptiveGlass: true,
            screenKey: CustomizeScreen.textScreenKey,
            controller: _scrollController,
            bottomPadding: 36,
            onBackgroundTap: () =>
                FocusManager.instance.primaryFocus?.unfocus(),
            header: LunaGlassPageHeader(
              title: '文本模型',
              backButtonKey: CustomizeScreen.textBackButtonKey,
              backRimAngleRad: -.28,
              onBack: () => Navigator.of(context).maybePop(),
              trailing: lunaSettingsSaveButton(
                key: CustomizeScreen.saveButtonKey,
                semanticsLabel: '保存配置',
                onTap: () => _persistCurrentConfig(),
              ),
            ),
            buildChildren: (context) => [
              ModelConfigOverview(
                rowKey: CustomizeScreen.primaryModelRowKey,
                fetchKey: CustomizeScreen.fetchModelsButtonKey,
                testKey: CustomizeScreen.testConnectionButtonKey,
                primaryModel: _primaryModel,
                fetching: _isFetchingModels,
                testing: _isTestingConnection,
                onPicker: _openModelPicker,
                onFetch: _busy ? null : _handleFetchModels,
                onTest: _busy ? null : _handleTestConnection,
                result: LunaRustBridge.connectionTestFor(_cardId).value,
              ),
              const SizedBox(height: 14),
              ModelConnectionSettings(
                protocolLabel: 'API 协议',
                protocols: ApiProtocol.values
                    .map(_shortProtocolName)
                    .toList(growable: false),
                selectedIndex: ApiProtocol.values.indexOf(_protocol),
                accent: accent,
                onSelected: (index) =>
                    _selectProtocol(ApiProtocol.values[index]),
                urlKey: CustomizeScreen.baseUrlFieldKey,
                urlController: _baseUrlController,
                urlHint: LunaRustBridge.protocolDefaultBaseUrl(_protocol),
                endpointCheck: _endpointCheck,
              ),
              const SizedBox(height: 14),
              LunaModelKeyIsland(
                scope: LunaModelKeyScope.text,
                cardId: _cardId,
                controller: _apiKeyController,
                fieldKey: CustomizeScreen.apiKeyFieldKey,
                enabled: !_busy,
              ),
              const SizedBox(height: 14),
              _advancedSettings(context, accent),
            ],
          );
        },
      );
}
