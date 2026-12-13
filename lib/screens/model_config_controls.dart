import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/luna_model_config_paper.dart';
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
  final _toolbarKey = GlobalKey();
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
      builder: (context) => ModelPaperDialog(
        title: widget.manualTitle,
        content: TextField(
          key: LunaModelPicker.manualIdKey,
          contextMenuBuilder: buildLunaTextMenu,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          style: LunaDesign.body.copyWith(
            color: LunaPaperStyle.of(context).ink,
          ),
          decoration: modelPaperInputDecoration(context, hint: '模型 ID'),
          onChanged: (value) => input = value,
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          ModelPaperAction(
            label: '取消',
            onPressed: () => Navigator.of(context).pop(),
          ),
          ModelPaperAction(
            label: '添加',
            tone: ModelPaperActionTone.primary,
            onPressed: () => Navigator.of(context).pop(input.trim()),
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
      final confirmed = await confirmModelPaperRemoval(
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
  }) => Row(
    key: selected ? LunaModelPicker.currentKey : null,
    children: [
      Expanded(
        child: ModelPaperRow(
          title: name,
          subtitle: name == id ? null : id,
          icon: selected
              ? (color) => LunaGlyph.check(color: color)
              : (color) => LunaGlyph.catalog(size: 18, color: color),
          selected: selected,
          highlight: selected,
          showChevron: false,
          onTap: enabled ? () => Navigator.of(context).pop(id) : null,
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(right: 4),
        child: ModelPaperIconButton(
          tooltip: '移除 $id',
          onPressed: enabled
              ? () => _confirmDelete(id, selected: selected)
              : null,
          icon: (color) => LunaGlyph.trash(size: 17, color: color),
        ),
      ),
    ],
  );

  Widget _toolbar(BuildContext context, ModelPickerData data) {
    final paper = LunaPaperStyle.of(context);
    return LunaPaperCard(
      key: _toolbarKey,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: LunaDesign.itemGap,
        children: [
          ModelConfigField(
            fieldKey: LunaModelPicker.searchKey,
            controller: _search,
            hint: '搜索模型名称或 ID',
            semanticsLabel: '搜索模型',
            onChanged: (_) => _searchChanged(),
            prefixIcon: Center(
              widthFactor: 1,
              child: LunaGlyph.search(size: 18, color: paper.muted),
            ),
            suffixIcon: _search.text.isEmpty
                ? null
                : ModelPaperIconButton(
                    tooltip: '清空搜索',
                    icon: (color) => LunaGlyph.close(size: 16, color: color),
                    onPressed: () {
                      _search.clear();
                      _searchChanged();
                    },
                  ),
          ),
          Wrap(
            spacing: LunaDesign.itemGap,
            runSpacing: 4,
            children: [
              ModelPaperAction(
                buttonKey: LunaModelPicker.fetchKey,
                icon: (color) => LunaGlyph.refresh(size: 17, color: color),
                label: data.fetching ? '刷新中…' : '刷新模型',
                tone: ModelPaperActionTone.outlined,
                onPressed: data.busy
                    ? null
                    : () {
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                        widget.onFetch();
                      },
              ),
              ModelPaperAction(
                buttonKey: LunaModelPicker.addKey,
                icon: (color) => LunaGlyph.plus(size: 17, color: color),
                label: '手动添加',
                onPressed: data.busy ? null : _add,
              ),
            ],
          ),
          if (data.fetching)
            LinearProgressIndicator(
              semanticsLabel: '正在刷新模型',
              color: paper.accent,
              backgroundColor: paper.border,
              borderRadius: BorderRadius.circular(4),
              minHeight: 3,
            ),
        ],
      ),
    );
  }

  List<Widget> _catalog(BuildContext context, ModelPickerData data) {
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
    final paper = LunaPaperStyle.of(context);
    const corner = Radius.circular(LunaDesign.cardRadius);
    return [
      if (!data.fetching && data.refreshMessage != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: LunaDesign.itemGap),
            child: ModelPaperStatus(
              message: data.refreshMessage!,
              tone: data.refreshFailed
                  ? ModelPaperStatusTone.error
                  : ModelPaperStatusTone.success,
            ),
          ),
        ),
      if (data.primaryModel.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: LunaDesign.sectionGap),
            child: ModelPaperGroup(
              title: '当前模型',
              child: _row(
                context,
                id: data.primaryModel,
                name: _name(data.primaryModel, current?.displayName),
                selected: true,
                enabled: !data.busy,
              ),
            ),
          ),
        ),
      if (matches.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: LunaDesign.sectionGap),
            child: ModelPaperStatus(
              message: data.fetching
                  ? '正在获取模型列表…'
                  : query.isNotEmpty
                  ? '没有匹配的其他模型'
                  : data.primaryModel.isEmpty
                  ? '暂无模型。请刷新模型列表，或手动输入模型 ID。'
                  : '暂无其他模型',
              icon: (color) => query.isEmpty
                  ? LunaGlyph.catalog(size: 18, color: color)
                  : LunaGlyph.search(size: 18, color: color),
            ),
          ),
        )
      else ...[
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: LunaDesign.sectionGap),
            child: ModelPaperSectionTitle(
              data.primaryModel.isEmpty ? '可用模型' : '其他模型',
            ),
          ),
        ),
        SliverList.builder(
          itemCount: matches.length,
          itemBuilder: (context, i) {
            final model = matches[i];
            // Draw one continuous paper group while keeping the catalog lazy.
            final radius = BorderRadius.vertical(
              top: i == 0 ? corner : Radius.zero,
              bottom: i == matches.length - 1 ? corner : Radius.zero,
            );
            return Material(
              key: ValueKey(model.id),
              color: paper.fill,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  if (i > 0) const ModelPaperRule(indent: 46),
                  _row(
                    context,
                    id: model.id,
                    name: _name(model.id, model.displayName),
                    selected: false,
                    enabled: !data.busy,
                  ),
                ],
              ),
            );
          },
        ),
      ],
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
                    child: Padding(
                      padding: insets,
                      child: ValueListenableBuilder(
                        valueListenable: widget.data,
                        builder: (context, data, _) => LayoutBuilder(
                          builder: (context, constraints) {
                            // Keep the toolbar fixed normally but let it scroll
                            // in a very short window with the keyboard open.
                            final fixedToolbar = constraints.maxHeight >= 224;
                            final toolbar = _toolbar(context, data);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (fixedToolbar) toolbar,
                                Expanded(
                                  child: CustomScrollView(
                                    controller: _scroll,
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior
                                            .onDrag,
                                    slivers: [
                                      if (!fixedToolbar)
                                        SliverToBoxAdapter(child: toolbar),
                                      ..._catalog(context, data),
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
                            );
                          },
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
    final result = this.result;
    return ModelPaperGroup(
      title: '模型选择',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModelPaperRow(
            rowKey: rowKey,
            title: '选择模型',
            subtitle: primaryModel.isEmpty ? '未选择模型' : primaryModel,
            icon: (color) => LunaGlyph.sparkleStar(color: color),
            onTap: onPicker,
          ),
          const ModelPaperRule(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(
              spacing: LunaDesign.itemGap,
              runSpacing: 4,
              children: [
                ModelPaperAction(
                  buttonKey: fetchKey,
                  onPressed: onFetch,
                  tone: ModelPaperActionTone.outlined,
                  busy: fetching,
                  icon: (color) => LunaGlyph.refresh(size: 17, color: color),
                  label: fetching ? '获取中…' : '获取模型',
                ),
                ModelPaperAction(
                  buttonKey: testKey,
                  onPressed: onTest,
                  busy: testing,
                  icon: (color) => LunaGlyph.pulseBolt(size: 17, color: color),
                  label: testing ? '测试中…' : '测试连接',
                ),
              ],
            ),
          ),
          if (result != null && !testing)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: ModelPaperStatus(
                message: result.message,
                detail: result.statusCode > 0
                    ? [
                        if (result.statusCode == 401 &&
                            result.detail.isNotEmpty)
                          result.detail,
                        if (result.statusCode > 0) 'HTTP ${result.statusCode}',
                      ].join('\n')
                    : null,
                tone: result.ok
                    ? ModelPaperStatusTone.success
                    : ModelPaperStatusTone.error,
              ),
            ),
        ],
      ),
    );
  }
}

class ModelConfigLabel extends StatelessWidget {
  const ModelConfigLabel(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: LunaDesign.rowTitle.copyWith(color: LunaPaperStyle.of(context).ink),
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
    this.invalid = false,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String? hint, semanticsLabel;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final Widget? prefixIcon, suffixIcon;
  final bool invalid;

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
        style: LunaDesign.body.copyWith(color: paper.ink),
        cursorColor: paper.accent,
        decoration: modelPaperInputDecoration(
          context,
          hint: hint,
          prefixIcon: prefixIcon,
          suffixIcon: suffixIcon,
          invalid: invalid,
        ),
      ),
    );
  }
}

/// Paper choices share a row when the labels fit; otherwise they reflow into
/// equally sized cells without shrinking or clipping accessibility text.
class ModelConfigSegment extends StatelessWidget {
  const ModelConfigSegment({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    final textStyle = LunaDesign.body.copyWith(fontWeight: FontWeight.w600);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 4.0;
        final defaultStyle = DefaultTextStyle.of(context).style;
        final scaler = MediaQuery.textScalerOf(context);
        var minWidth = 48.0;
        for (final label in labels) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: defaultStyle.merge(textStyle)),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          )..layout();
          if (painter.width + 20 > minWidth) minWidth = painter.width + 20;
          painter.dispose();
        }
        // Balance a 3/4-way choice into at most two columns when a single row
        // would clip. With very large type, a one-column choice is still usable.
        final available = constraints.maxWidth - 8;
        final perRow = available >= labels.length * (minWidth + gap) - gap
            ? labels.length
            : available >= 2 * minWidth + gap
            ? 2
            : 1;
        final width = (available - (perRow - 1) * gap) / perRow;
        return DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(
              color: paper.border,
              width: LunaDesign.ruleWidth,
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < labels.length; i++)
                  SizedBox(
                    width: width,
                    child: Semantics(
                      selected: i == selectedIndex,
                      inMutuallyExclusiveGroup: true,
                      child: TextButton(
                        onPressed: () => onSelected(i),
                        style: TextButton.styleFrom(
                          foregroundColor: i == selectedIndex
                              ? LunaColors.onFill(paper.accent)
                              : paper.ink,
                          backgroundColor: i == selectedIndex
                              ? paper.accent
                              : Colors.transparent,
                          textStyle: textStyle,
                          minimumSize: const Size(0, 44),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: Text(labels[i], textAlign: TextAlign.center),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class ModelConnectionSettings extends StatelessWidget {
  const ModelConnectionSettings({
    super.key,
    required this.protocolLabel,
    required this.protocols,
    required this.selectedIndex,
    required this.onSelected,
    required this.urlKey,
    required this.urlController,
    required this.urlHint,
    required this.endpointCheck,
  });

  final String protocolLabel;
  final List<String> protocols;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Key urlKey;
  final TextEditingController urlController;
  final String urlHint;
  final EndpointValidationDto endpointCheck;

  @override
  Widget build(BuildContext context) => ModelPaperGroup(
    title: '服务连接',
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: LunaDesign.itemGap,
        children: [
          ModelConfigLabel(protocolLabel),
          ModelConfigSegment(
            labels: protocols,
            selectedIndex: selectedIndex,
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
            invalid: !endpointCheck.isValid,
          ),
          if (!endpointCheck.isValid)
            ModelPaperStatus(
              message: endpointCheck.errorMessage,
              tone: ModelPaperStatusTone.error,
            ),
        ],
      ),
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
