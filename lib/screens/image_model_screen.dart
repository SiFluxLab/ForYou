import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/screens/model_config_controls.dart';
import 'package:foryou/services/luna_model_keys.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_model_key_island.dart';

/// Per-character image generation model configuration.
class ImageModelConfigScreen extends StatefulWidget {
  const ImageModelConfigScreen({super.key, this.cardId});

  final String? cardId;

  static const Key screenKey = Key('luna_image_model_screen');
  static const Key backButtonKey = Key('luna_image_model_back');
  static const Key saveButtonKey = Key('luna_image_model_save');
  static const Key baseUrlFieldKey = Key('luna_image_model_base_url');
  static const Key apiKeyFieldKey = Key('luna_image_model_api_key');
  static const Key primaryModelRowKey = Key('luna_image_model_primary');
  static const Key fetchModelsButtonKey = Key('luna_image_model_fetch');
  static const Key testConnectionButtonKey = Key('luna_image_model_test');

  static const List<ImageApiProtocol> visibleProtocols = <ImageApiProtocol>[
    ImageApiProtocol.openAiImages,
    ImageApiProtocol.geminiImage,
  ];

  static const List<ImageQuality> qualities = <ImageQuality>[
    ImageQuality.auto,
    ImageQuality.low,
    ImageQuality.medium,
    ImageQuality.high,
  ];

  @override
  State<ImageModelConfigScreen> createState() => _ImageModelConfigScreenState();
}

class _ImageModelConfigScreenState extends State<ImageModelConfigScreen>
    with ModelPickerState<ImageModelConfigScreen> {
  final ScrollController _scrollController = ScrollController();
  late final _cardId = widget.cardId ?? LunaRustBridge.activeCharacterCard.id;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _apiKeyController;

  late ImageApiProtocol _protocol;
  late String _primaryModel;
  late List<ModelCatalogEntry> _models;
  late ImageQuality _quality;
  bool _isSaving = false;
  bool _isFetchingModels = false;
  bool _isTestingConnection = false;
  ConnectionTestResultDto? _testResult;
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
    final ImageProviderConfigDto initial = LunaRustBridge.imageModelFor(_cardId)
        .value;
    _protocol = initial.protocol;
    _primaryModel = initial.primaryModel;
    _models = List<ModelCatalogEntry>.from(initial.models);
    _quality = initial.quality;

    _baseUrlController = TextEditingController(text: initial.baseUrl)
      ..addListener(_handleBaseUrlChanged);
    _apiKeyController = TextEditingController();

    _endpointCheck = _validateBaseUrl();
  }

  @override
  void dispose() {
    _baseUrlController.removeListener(_handleBaseUrlChanged);
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  EndpointValidationDto _validateBaseUrl() => validateModelEndpoint(
    _protocol,
    _baseUrlController,
    LunaRustBridge.validateImageEndpoint,
  );

  void _handleBaseUrlChanged() {
    final next = _validateBaseUrl();
    setState(() => _endpointCheck = next);
  }

  void _selectProtocol(ImageApiProtocol nextProtocol) => selectModelProtocol(
    current: _protocol,
    next: nextProtocol,
    controller: _baseUrlController,
    defaultUrl: LunaRustBridge.imageProtocolDefaultBaseUrl,
    onSelect: (protocol) => setState(() => _protocol = protocol),
    revalidate: _handleBaseUrlChanged,
    cursorAtEnd: true,
  );

  Future<void> _saveConfig() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_isSaving) return;
    if (!confirmModelEndpoint(context, _endpointCheck)) return;

    updateModelState(() => _isSaving = true);
    try {
      final enteredKey = _apiKeyController.text.trim();
      final ImageProviderConfigDto saved =
          await LunaRustBridge.saveImageConfiguration(
            cardId: _cardId,
            protocol: _protocol,
            baseUrl: _baseUrlController.text,
            primaryModel: _primaryModel,
            models: _models,
            quality: _quality,
            newApiKey: enteredKey.isEmpty ? null : enteredKey,
          );
      if (!mounted) return;
      _apiKeyController.clear();
      updateModelState(() {
        _baseUrlController.text = saved.baseUrl;
        _primaryModel = saved.primaryModel;
        _models = List<ModelCatalogEntry>.from(saved.models);
        _quality = saved.quality;
      });
      HapticFeedback.lightImpact();
      showLunaToast(context, '已保存生图配置');
    } catch (error) {
      if (mounted) {
        showLunaToast(context, '保存失败：$error', isError: true);
      }
    } finally {
      if (mounted) updateModelState(() => _isSaving = false);
    }
  }

  Future<void> _fetchModels({bool fromPicker = false}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_busy) return;
    if (!confirmModelEndpoint(context, _endpointCheck)) {
      updateModelState(() {
        _refreshMessage = _endpointCheck.errorMessage;
        _refreshFailed = true;
      });
      return;
    }

    final protocol = _protocol;
    final baseUrl = _endpointCheck.normalizedBaseUrl;
    updateModelState(() {
      _isFetchingModels = true;
      _refreshMessage = null;
    });
    try {
      final FetchModelsResultDto res =
          await LunaRustBridge.fetchImageModelsList(
            cardId: _cardId,
            protocol: protocol,
            baseUrl: baseUrl,
            apiKeyOverride: _apiKeyController.text.trim(),
          );
      if (!mounted ||
          _protocol != protocol ||
          _endpointCheck.normalizedBaseUrl != baseUrl) {
        return;
      }
      final message = res.ok ? '已获取 ${res.models.length} 个模型' : res.message;
      updateModelState(() {
        _refreshMessage = message;
        _refreshFailed = !res.ok;
      });
      if (res.ok) {
        final merged = mergeModelCatalog(
          _models,
          res.models,
          preferManual: true,
        );
        updateModelState(() {
          _models = merged;
          if (_primaryModel.isEmpty && merged.isNotEmpty) {
            _primaryModel = merged.first.id;
          }
        });
        HapticFeedback.lightImpact();
      }
      if (!fromPicker) showLunaToast(context, message, isError: !res.ok);
    } finally {
      if (mounted) {
        updateModelState(() => _isFetchingModels = false);
      }
    }
  }

  Future<void> _testConnection() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_isTestingConnection) return;
    if (!confirmModelEndpoint(context, _endpointCheck)) return;

    updateModelState(() => _isTestingConnection = true);
    try {
      final ConnectionTestResultDto res =
          await LunaRustBridge.testImageConnection(
            cardId: _cardId,
            protocol: _protocol,
            baseUrl: _baseUrlController.text,
            modelId: _primaryModel,
            apiKeyOverride: _apiKeyController.text.trim(),
          );
      if (!mounted) return;
      setState(() => _testResult = res);
      HapticFeedback.lightImpact();
      showLunaToast(context, res.message, isError: !res.ok);
    } finally {
      if (mounted) updateModelState(() => _isTestingConnection = false);
    }
  }

  void _openModelPicker() => openModelPicker(
    onFetch: () => _fetchModels(fromPicker: true),
    onSelect: _selectModel,
    onDelete: _deleteModel,
    onAdd: _addManualModel,
    manualTitle: '手动添加生图模型',
  );

  void _addManualModel(String modelId) {
    updateModelState(() {
      if (!_models.any((entry) => entry.id == modelId)) {
        _models = [
          ModelCatalogEntry(
            id: modelId,
            displayName: modelId,
            ownedBy: 'manual',
            isManual: true,
          ),
          ..._models,
        ];
      }
      _primaryModel = modelId;
    });
  }

  void _selectModel(String modelId) {
    HapticFeedback.selectionClick();
    updateModelState(() => _primaryModel = modelId);
  }

  void _deleteModel(String modelId) {
    HapticFeedback.selectionClick();
    updateModelState(() {
      _models = _models.where((model) => model.id != modelId).toList();
      if (_primaryModel == modelId) _primaryModel = '';
    });
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppearanceConfigDto>(
        valueListenable: LunaRustBridge.appearanceConfig,
        builder: (context, appearance, _) {
          final accent = Color(appearance.accentColor);
          final protocols = ImageModelConfigScreen.visibleProtocols;
          final protocolIndex = protocols.indexOf(_protocol);
          final qualities = ImageModelConfigScreen.qualities;
          return LunaSettingsPage(
            adaptiveGlass: true,
            screenKey: ImageModelConfigScreen.screenKey,
            controller: _scrollController,
            bottomPadding: 36,
            onBackgroundTap: () =>
                FocusManager.instance.primaryFocus?.unfocus(),
            header: LunaGlassPageHeader(
              title: '生图模型',
              backButtonKey: ImageModelConfigScreen.backButtonKey,
              backRimAngleRad: -.28,
              onBack: () => Navigator.of(context).maybePop(),
              trailing: lunaSettingsSaveButton(
                key: ImageModelConfigScreen.saveButtonKey,
                semanticsLabel: '保存生图配置',
                onTap: _saveConfig,
              ),
            ),
            buildChildren: (context) => [
              ModelConfigOverview(
                rowKey: ImageModelConfigScreen.primaryModelRowKey,
                fetchKey: ImageModelConfigScreen.fetchModelsButtonKey,
                testKey: ImageModelConfigScreen.testConnectionButtonKey,
                primaryModel: _primaryModel,
                fetching: _isFetchingModels,
                testing: _isTestingConnection,
                onPicker: _openModelPicker,
                onFetch: _busy ? null : _fetchModels,
                onTest: _busy ? null : _testConnection,
                result: _testResult,
              ),
              const SizedBox(height: 14),
              ModelConnectionSettings(
                protocolLabel: '生图协议',
                protocols: protocols
                    .map(LunaRustBridge.imageProtocolShortLabel)
                    .toList(growable: false),
                selectedIndex: protocolIndex < 0 ? 0 : protocolIndex,
                accent: accent,
                onSelected: (index) => _selectProtocol(protocols[index]),
                urlKey: ImageModelConfigScreen.baseUrlFieldKey,
                urlController: _baseUrlController,
                urlHint: LunaRustBridge.imageProtocolDefaultBaseUrl(_protocol),
                endpointCheck: _endpointCheck,
              ),
              const SizedBox(height: 14),
              LunaModelKeyIsland(
                scope: LunaModelKeyScope.image,
                cardId: _cardId,
                controller: _apiKeyController,
                fieldKey: ImageModelConfigScreen.apiKeyFieldKey,
                enabled: !_busy,
              ),
              const SizedBox(height: 14),
              LunaPaperCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    const ModelConfigLabel('生图质量'),
                    ModelConfigSegment(
                      labels: qualities
                          .map(LunaRustBridge.imageQualityLabel)
                          .toList(growable: false),
                      selectedIndex: qualities.indexOf(_quality),
                      accent: accent,
                      onSelected: (index) {
                        HapticFeedback.selectionClick();
                        setState(() => _quality = qualities[index]);
                      },
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}
