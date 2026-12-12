import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_destructive_confirmation.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/luna_page_route.dart';
import 'package:foryou/widgets/luna_text_menu.dart';

typedef ModelPickerData = ({
  String primaryModel,
  List<ModelCatalogEntry> models,
  bool busy,
  bool fetching,
  String? refreshMessage,
  bool refreshFailed,
});

/// The pushed catalog follows the settings draft, not a second persisted model.
mixin ModelPickerState<T extends StatefulWidget> on State<T> {
  ValueNotifier<ModelPickerData>? _pickerData;

  @protected
  ModelPickerData get modelPickerData;

  @protected
  void updateModelState(VoidCallback change) {
    setState(change);
    _pickerData?.value = modelPickerData;
  }

  @protected
  Future<void> openModelPicker({
    required Future<void> Function() onFetch,
    required ValueChanged<String> onSelect,
    required ValueChanged<String> onDelete,
    required ValueChanged<String> onAdd,
    required String manualTitle,
  }) async {
    if (_pickerData != null) return;
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    final data = _pickerData = ValueNotifier(modelPickerData);
    final route = LunaGlassPageRoute<String>(
      builder: (_) => LunaModelPicker(
        data: data,
        onFetch: onFetch,
        onDelete: onDelete,
        onAdd: onAdd,
        manualTitle: manualTitle,
      ),
    );
    final selected = await Navigator.of(context).push(route);
    if (mounted && selected != null) onSelect(selected);
    await route.completed;
    _pickerData = null;
    data.dispose();
  }
}

class LunaModelPicker extends StatefulWidget {
  const LunaModelPicker({
    super.key,
    required this.data,
    required this.onFetch,
    required this.onDelete,
    required this.onAdd,
    required this.manualTitle,
  });

  static const panelKey = Key('luna_model_picker_page');
  static const backKey = Key('luna_model_picker_back');
  static const searchKey = Key('luna_model_picker_search');
  static const fetchKey = Key('luna_model_picker_fetch');
  static const addKey = Key('luna_model_picker_add');
  static const currentKey = Key('luna_model_picker_current');
  static const manualIdKey = Key('luna_model_picker_manual_id');

  final ValueListenable<ModelPickerData> data;
  final Future<void> Function() onFetch;
  final ValueChanged<String> onDelete;
  final ValueChanged<String> onAdd;
  final String manualTitle;

  @override
  State<LunaModelPicker> createState() => _LunaModelPickerState();
}

class _LunaModelPickerState extends State<LunaModelPicker> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  bool _confirmingDelete = false;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _searchChanged() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {});
  }

  Future<void> _add() async {
    FocusManager.instance.primaryFocus?.unfocus();
    var input = '';
    final added = await showLunaGlassPopup<String>(
      context,
      builder: (context) => AlertDialog(
        title: Text(widget.manualTitle),
        content: TextField(
          key: LunaModelPicker.manualIdKey,
          contextMenuBuilder: buildLunaTextMenu,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: '模型 ID'),
          onChanged: (value) => input = value,
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(input.trim()),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (mounted &&
        added != null &&
        added.isNotEmpty &&
        !widget.data.value.busy) {
      _search.clear();
      _searchChanged();
      widget.onAdd(added);
    }
  }

  Future<void> _confirmDelete(String id, {required bool selected}) async {
    if (_confirmingDelete) return;
    _confirmingDelete = true;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      final confirmed = await showLunaDestructiveConfirmation(
        context,
        title: '移除模型？',
        message: selected ? '$id\n同时清除当前模型选择。' : id,
        confirmLabel: '移除',
      );
      if (mounted && confirmed && !widget.data.value.busy) widget.onDelete(id);
    } finally {
      _confirmingDelete = false;
    }
  }

  Widget _row(
    BuildContext context, {
    required String id,
    required String name,
    required bool selected,
    required bool enabled,
    required Color accent,
  }) {
    final paper = LunaPaperStyle.of(context);
    return Row(
      key: selected ? LunaModelPicker.currentKey : null,
      children: [
        Expanded(
          child: Semantics(
            selected: selected,
            child: InkWell(
              onTap: enabled ? () => Navigator.of(context).pop(id) : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 11, 6, 11),
                child: Row(
                  spacing: 10,
                  children: [
                    if (selected)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: LunaGlyph.check(
                            size: 13,
                            color: LunaColors.onFill(accent),
                          ),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (selected)
                            Text(
                              '当前模型',
                              style: TextStyle(
                                color: paper.muted,
                                fontSize: 12,
                              ),
                            ),
                          Text(
                            name,
                            style: TextStyle(
                              color: paper.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (name != id)
                            Text(
                              id,
                              style: TextStyle(
                                color: paper.muted,
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '移除 $id',
          onPressed: enabled
              ? () => _confirmDelete(id, selected: selected)
              : null,
          icon: LunaGlyph.trash(size: 17, color: paper.muted),
        ),
      ],
    );
  }

  Widget _toolbar(ModelPickerData data) => LunaPaperCard(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ModelConfigField(
          fieldKey: LunaModelPicker.searchKey,
          controller: _search,
          hint: '搜索模型名称或 ID',
          onChanged: (_) => _searchChanged(),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空搜索',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _search.clear();
                    _searchChanged();
                  },
                ),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              key: LunaModelPicker.fetchKey,
              icon: const Icon(Icons.refresh),
              label: Text(data.fetching ? '刷新中…' : '刷新模型'),
              onPressed: data.busy
                  ? null
                  : () {
                      _scroll.jumpTo(0);
                      widget.onFetch();
                    },
            ),
            TextButton.icon(
              key: LunaModelPicker.addKey,
              icon: const Icon(Icons.add),
              label: const Text('手动添加'),
              onPressed: data.busy ? null : _add,
            ),
          ],
        ),
        if (data.fetching)
          const LinearProgressIndicator(semanticsLabel: '正在刷新模型'),
      ],
    ),
  );

  List<Widget> _catalog(
    BuildContext context,
    ModelPickerData data,
    Color accent,
  ) {
    final query = _search.text.trim().toLowerCase();
    final matches = [
      for (final m in data.models)
        if (m.id != data.primaryModel &&
            (query.isEmpty ||
                m.id.toLowerCase().contains(query) ||
                m.displayName.toLowerCase().contains(query)))
          m,
    ];
    final current = data.models
        .where((m) => m.id == data.primaryModel)
        .firstOrNull;
    final pageInk = LunaBackdropStyle.pageForegroundOf(context);
    return [
      if (!data.fetching && data.refreshMessage != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(
                data.refreshMessage!,
                style: TextStyle(
                  color: data.refreshFailed
                      ? lunaSettingsErrorColor(context)
                      : pageInk,
                ),
              ),
            ),
          ),
        ),
      if (data.primaryModel.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: LunaPaperCard(
              child: _row(
                context,
                id: data.primaryModel,
                name: _name(data.primaryModel, current?.displayName),
                selected: true,
                enabled: !data.busy,
                accent: accent,
              ),
            ),
          ),
        ),
      if (matches.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
            child: Text(
              data.fetching
                  ? '正在获取模型列表…'
                  : query.isNotEmpty
                  ? '没有匹配的其他模型'
                  : data.primaryModel.isEmpty
                  ? '暂无模型。请刷新模型列表，或手动输入模型 ID。'
                  : '暂无其他模型',
              style: TextStyle(color: pageInk),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.only(top: 12),
          sliver: SliverList.separated(
            itemCount: matches.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, i) {
              final model = matches[i];
              return LunaPaperCard(
                key: ValueKey(model.id),
                child: _row(
                  context,
                  id: model.id,
                  name: _name(model.id, model.displayName),
                  selected: false,
                  enabled: !data.busy,
                  accent: accent,
                ),
              );
            },
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    key: LunaModelPicker.panelKey,
    backgroundColor: Colors.transparent,
    body: LunaPageBackdrop(
      isChat: false,
      adaptiveGlass: true,
      child: Builder(
        builder: (context) {
          final insets = LunaResponsive.pagePadding(context);
          final maxWidth =
              LunaResponsive.contentMaxWidth(context) + insets.horizontal;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LunaGlassPageHeader(
                    title: '选择模型',
                    backButtonKey: LunaModelPicker.backKey,
                    onBack: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: ValueListenableBuilder(
                      valueListenable: LunaRustBridge.appearanceConfig,
                      builder: (context, appearance, _) =>
                          ValueListenableBuilder(
                            valueListenable: widget.data,
                            builder: (context, data, _) => Padding(
                              padding: EdgeInsets.only(
                                left: insets.left,
                                right: insets.right,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _toolbar(data),
                                  Expanded(
                                    child: CustomScrollView(
                                      controller: _scroll,
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior
                                              .onDrag,
                                      slivers: [
                                        ..._catalog(
                                          context,
                                          data,
                                          Color(appearance.accentColor),
                                        ),
                                        SliverToBoxAdapter(
                                          child: SizedBox(
                                            height:
                                                24 +
                                                MediaQuery.paddingOf(context)
                                                    .bottom,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  static String _name(String id, String? displayName) =>
      (displayName == null || displayName.trim().isEmpty) ? id : displayName;
}

class ModelConfigOverview extends StatelessWidget {
  const ModelConfigOverview({
    super.key,
    required this.rowKey,
    required this.fetchKey,
    required this.testKey,
    required this.primaryModel,
    required this.fetching,
    required this.testing,
    required this.onPicker,
    required this.onFetch,
    required this.onTest,
    this.result,
  });

  final Key rowKey, fetchKey, testKey;
  final String primaryModel;
  final bool fetching, testing;
  final VoidCallback onPicker;
  final VoidCallback? onFetch, onTest;
  final ConnectionTestResultDto? result;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    final result = this.result;
    return LunaPaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: rowKey,
            onTap: onPicker,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Row(
                spacing: 12,
                children: [
                  LunaGlyph.sparkleStar(
                    size: 22,
                    color: LunaBackdropStyle.glassForegroundOf(context),
                    filled: true,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前模型',
                          style: TextStyle(color: paper.muted, fontSize: 13),
                        ),
                        Text(
                          primaryModel.isEmpty ? '未选择模型' : primaryModel,
                          style: TextStyle(
                            color: paper.ink,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '选择模型',
                          style: TextStyle(color: paper.accent, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  LunaGlyph.chevronRight(size: 16, color: paper.muted),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.icon(
                  key: testKey,
                  onPressed: onTest,
                  style: FilledButton.styleFrom(
                    backgroundColor: paper.accent,
                    foregroundColor: LunaColors.onFill(paper.accent),
                  ),
                  icon: testing ? _spinner() : const Icon(Icons.bolt, size: 18),
                  label: Text(testing ? '测试中…' : '测试连接'),
                ),
                TextButton.icon(
                  key: fetchKey,
                  onPressed: onFetch,
                  icon: fetching
                      ? _spinner()
                      : const Icon(Icons.refresh, size: 18),
                  label: Text(fetching ? '获取中…' : '获取模型'),
                ),
              ],
            ),
          ),
          if (result != null && !testing)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  [
                    result.message,
                    if (result.statusCode == 401 && result.detail.isNotEmpty)
                      result.detail,
                    if (result.statusCode > 0) 'HTTP ${result.statusCode}',
                  ].join('\n'),
                  style: TextStyle(
                    color: result.ok
                        ? paper.ink
                        : lunaSettingsErrorColor(context),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static Widget _spinner() => const SizedBox.square(
    dimension: 15,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}

class ModelConfigLabel extends StatelessWidget {
  const ModelConfigLabel(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: TextStyle(
      color: LunaPaperStyle.of(context).ink,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
  );
}

class ModelConfigField extends StatelessWidget {
  const ModelConfigField({
    super.key,
    required this.fieldKey,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
    this.onChanged,
    this.prefixIcon,
    this.suffixIcon,
    this.semanticsLabel,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String? hint, semanticsLabel;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final Widget? prefixIcon, suffixIcon;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    return Semantics(
      label: semanticsLabel,
      child: TextField(
        key: fieldKey,
        contextMenuBuilder: buildLunaTextMenu,
        controller: controller,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        minLines: 1,
        maxLines: maxLines,
        textInputAction: TextInputAction.done,
        onChanged: onChanged,
        style: TextStyle(color: paper.ink, fontSize: 14),
        decoration: InputDecoration(
          filled: true,
          fillColor: paper.ink.withValues(alpha: .06),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          hintText: hint,
          hintStyle: TextStyle(color: paper.muted),
          prefixIcon: prefixIcon,
          suffixIcon: suffixIcon,
        ),
      ),
    );
  }
}

/// Paper group + shared sliding capsule for compact choices (2–4 options).
class ModelConfigSegment extends StatelessWidget {
  const ModelConfigSegment({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.accent,
    required this.onSelected,
  });

  final List<String> labels;
  final int selectedIndex;
  final Color accent;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => LunaSlidingLiquidSegment(
    labels: labels,
    selectedIndex: selectedIndex,
    accent: accent,
    onSelected: onSelected,
    height: 44,
    fontSize: 13,
  );
}

class ModelConnectionSettings extends StatelessWidget {
  const ModelConnectionSettings({
    super.key,
    required this.protocolLabel,
    required this.protocols,
    required this.selectedIndex,
    required this.accent,
    required this.onSelected,
    required this.urlKey,
    required this.urlController,
    required this.urlHint,
    required this.endpointCheck,
  });

  final String protocolLabel;
  final List<String> protocols;
  final int selectedIndex;
  final Color accent;
  final ValueChanged<int> onSelected;
  final Key urlKey;
  final TextEditingController urlController;
  final String urlHint;
  final EndpointValidationDto endpointCheck;

  @override
  Widget build(BuildContext context) => LunaPaperCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        ModelConfigLabel(protocolLabel),
        ModelConfigSegment(
          labels: protocols,
          selectedIndex: selectedIndex,
          accent: accent,
          onSelected: onSelected,
        ),
        const SizedBox(height: 2),
        const ModelConfigLabel('API 地址'),
        ModelConfigField(
          fieldKey: urlKey,
          controller: urlController,
          hint: urlHint,
          keyboardType: TextInputType.url,
          maxLines: 3,
          semanticsLabel: 'API 地址',
        ),
        if (!endpointCheck.isValid)
          Text(
            endpointCheck.errorMessage,
            style: TextStyle(
              color: lunaSettingsErrorColor(context),
              fontSize: 13,
            ),
          ),
      ],
    ),
  );
}

EndpointValidationDto validateModelEndpoint<P>(
  P protocol,
  TextEditingController controller,
  EndpointValidationDto Function({
    required P protocol,
    required String rawBaseUrl,
  })
  validate,
) => validate(protocol: protocol, rawBaseUrl: controller.text);

void selectModelProtocol<P>({
  required P current,
  required P next,
  required TextEditingController controller,
  required String Function(P) defaultUrl,
  required ValueChanged<P> onSelect,
  required VoidCallback revalidate,
  bool cursorAtEnd = false,
}) {
  if (current == next) return;
  HapticFeedback.selectionClick();
  final currentUrl = controller.text.trim();
  onSelect(next);
  if (currentUrl.isEmpty || currentUrl == defaultUrl(current)) {
    final replacement = defaultUrl(next);
    final value = TextEditingValue(
      text: replacement,
      selection: cursorAtEnd
          ? TextSelection.collapsed(offset: replacement.length)
          : const TextSelection.collapsed(offset: -1),
    );
    if (value != controller.value) {
      controller.value = value;
      return;
    }
  }
  revalidate();
}

bool confirmModelEndpoint(
  BuildContext context,
  EndpointValidationDto check, {
  VoidCallback? onInvalid,
}) {
  if (check.isValid) return true;
  onInvalid?.call();
  showLunaToast(context, check.errorMessage, isError: true);
  return false;
}

List<ModelCatalogEntry> mergeModelCatalog(
  List<ModelCatalogEntry> current,
  List<ModelCatalogEntry> remote, {
  required bool preferManual,
}) {
  final manual = current.where((model) => model.isManual);
  if (preferManual) {
    final manualIds = {for (final model in manual) model.id};
    return [
      ...manual,
      for (final model in remote)
        if (!manualIds.contains(model.id)) model,
    ];
  }
  final remoteIds = {for (final model in remote) model.id};
  return [
    for (final model in manual)
      if (!remoteIds.contains(model.id)) model,
    ...remote,
  ];
}
