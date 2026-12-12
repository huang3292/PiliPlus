import 'package:PiliPlus/pages/filter_rules/conflict.dart';
import 'package:PiliPlus/pages/filter_rules/controller.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 新建/修改一条规则。条件、字段、匹配方式、动作全部从列表里点出来；
/// 只有文本/正则需要自己写内容，底部会按每个勾选的范围分别预览。
Future<void> showRuleEditorDialog(
  BuildContext context, {
  required FilterRule rule,
  required ValueChanged<FilterRule> onSave,
}) {
  return showDialog(
    context: context,
    builder: (_) => _RuleEditorDialog(rule: rule, onSave: onSave),
  );
}

class _RuleEditorDialog extends StatefulWidget {
  final FilterRule rule;
  final ValueChanged<FilterRule> onSave;

  const _RuleEditorDialog({required this.rule, required this.onSave});

  @override
  State<_RuleEditorDialog> createState() => _RuleEditorDialogState();
}

class _RuleEditorDialogState extends State<_RuleEditorDialog> {
  late final Set<FilterTarget> _targets;
  late List<FilterCondition> _conditions;
  late FilterAction? _action;
  late Set<VideoContext> _videoContexts;
  late Set<DynamicContext> _dynamicContexts;
  late bool _videoContextsTouched;
  late bool _dynamicContextsTouched;
  late int _priority;
  final _sampleController = TextEditingController();

  FilterRule get _draft => FilterRule(
    id: widget.rule.id,
    enabled: widget.rule.enabled,
    targets: {..._targets},
    conditions: [for (final condition in _conditions) condition],
    action: _action,
    source: widget.rule.source,
    videoContexts: _videoContextsTouched ? {..._videoContexts} : null,
    dynamicContexts: _dynamicContextsTouched ? {..._dynamicContexts} : null,
    priority: _priority,
  );

  String? get _problem => _draft.problem();
  bool get _canSave => _problem == null;

  @override
  void initState() {
    super.initState();
    _targets = {...widget.rule.targets};
    _conditions = [...widget.rule.conditions];
    _action = widget.rule.action;
    _videoContexts = {...?widget.rule.videoContexts};
    _dynamicContexts = {...?widget.rule.dynamicContexts};
    _videoContextsTouched = widget.rule.videoContexts != null;
    _dynamicContextsTouched = widget.rule.dynamicContexts != null;
    _priority = widget.rule.priority;
    if (!_videoContextsTouched) _videoContexts.addAll(VideoContext.values);
    if (!_dynamicContextsTouched)
      _dynamicContexts.addAll(DynamicContext.values);
    _sampleController.addListener(_onSampleChanged);
  }

  void _onSampleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _sampleController.dispose();
    super.dispose();
  }

  List<FilterField> get _availableFields {
    final fields = FilterField.values
        .where((field) => field.userVisible)
        .where(
          (field) => _targets.isEmpty || _targets.every(field.availableFor),
        )
        .toList(growable: false);
    return fields;
  }

  Future<void> _addCondition() async {
    final fields = _availableFields;
    if (fields.isEmpty) {
      SmartDialog.showToast('这几个范围没有共同的判断依据，请少勾一个范围');
      return;
    }
    final field = fields.first;
    final initial = FilterCondition(
      field: field,
      op: allowedOps(field).first,
      values: switch (field.kind) {
        FilterFieldKind.toggle => const ['1'],
        FilterFieldKind.choice => [FilterField.optionsFor(field).first.$1],
        FilterFieldKind.list => const [],
        _ => const [''],
      },
    );
    final condition = await showDialog<FilterCondition>(
      context: context,
      builder: (_) => _ConditionEditorDialog(
        initial: initial,
        availableFields: fields,
      ),
    );
    if (condition == null) return;
    setState(() => _conditions.add(condition));
  }

  Future<void> _editCondition(int index) async {
    final condition = await showDialog<FilterCondition>(
      context: context,
      builder: (_) => _ConditionEditorDialog(
        initial: _conditions[index],
        availableFields: _availableFields,
      ),
    );
    if (condition == null) return;
    setState(() => _conditions[index] = condition);
  }

  Future<void> _pickAction() async {
    const followDefault = 0;
    final current = _action == null ? followDefault : _action!.index + 1;
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SelectDialog<int>(
        title: '命中之后',
        value: current,
        values: const [
          (followDefault, '跟随范围默认'),
          (1, '占位遮罩'),
          (2, '折叠成一行'),
          (3, '完全隐藏'),
        ],
      ),
    );
    if (picked == null) return;
    setState(
      () => _action = picked == followDefault
          ? null
          : FilterAction.values[picked - 1],
    );
  }

  Future<void> _confirm() async {
    final draft = _draft;
    if (draft.problem() != null) return;
    final conflicts = FilterStore.activeExempts.where(
      (entry) => draft.targetsUid(entry.uid),
    );
    if (!await confirmExemptConflicts(context, conflicts, action: '保存这条隐藏规则')) {
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onSave(draft);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final problem = _problem;
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints.tightFor(width: 390),
      title: const Text('隐藏规则'),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _label('在哪些地方生效（可多选）'),
              for (final target in kFilterScopes)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(target.label, style: theme.textTheme.bodyMedium),
                  value: _targets.contains(target),
                  onChanged: (value) => setState(() {
                    if (value ?? false) {
                      if (target == FilterTarget.video &&
                          !_videoContextsTouched) {
                        _videoContexts = {
                          ...FilterStore.defaults.videoContexts,
                        };
                        _videoContextsTouched = true;
                      }
                      if (target == FilterTarget.dyn &&
                          !_dynamicContextsTouched) {
                        _dynamicContexts = {
                          ...FilterStore.defaults.dynamicContexts,
                        };
                        _dynamicContextsTouched = true;
                      }
                      _targets.add(target);
                    } else {
                      _targets.remove(target);
                    }
                  }),
                ),
              if (_targets.contains(FilterTarget.video)) ...[
                _label('视频生效场景'),
                if (!_videoContextsTouched) _note('旧规则当前默认全部视频场景；改动后只生效勾选场景'),
                for (final context in VideoContext.values)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.label,
                      style: theme.textTheme.bodyMedium,
                    ),
                    value: _videoContexts.contains(context),
                    onChanged: (value) => setState(() {
                      _videoContextsTouched = true;
                      if (value ?? false) {
                        _videoContexts.add(context);
                      } else {
                        _videoContexts.remove(context);
                      }
                    }),
                  ),
              ],
              if (_targets.contains(FilterTarget.dyn)) ...[
                _label('动态生效场景'),
                if (!_dynamicContextsTouched) _note('旧规则当前默认全部动态场景；改动后只生效勾选场景'),
                for (final context in DynamicContext.values)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.label,
                      style: theme.textTheme.bodyMedium,
                    ),
                    value: _dynamicContexts.contains(context),
                    onChanged: (value) => setState(() {
                      _dynamicContextsTouched = true;
                      if (value ?? false) {
                        _dynamicContexts.add(context);
                      } else {
                        _dynamicContexts.remove(context);
                      }
                    }),
                  ),
              ],
              Divider(color: theme.colorScheme.outlineVariant),
              _label('条件（全部满足才命中）'),
              if (_conditions.isEmpty)
                _note('至少添加一个条件', theme.colorScheme.error),
              for (var i = 0; i < _conditions.length; i++)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: Text('${i + 1}'),
                    title: Text(
                      _conditions[i].describe(),
                      style: theme.textTheme.bodyMedium,
                    ),
                    subtitle: Text(
                      _conditions[i].problem() ?? '点击修改这个条件',
                      style: TextStyle(
                        fontSize: 12,
                        color: _conditions[i].problem() == null
                            ? theme.colorScheme.outline
                            : theme.colorScheme.error,
                      ),
                    ),
                    onTap: () => _editCondition(i),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '修改条件',
                          onPressed: () => _editCondition(i),
                          icon: const Icon(Icons.edit_outlined, size: 19),
                        ),
                        IconButton(
                          tooltip: '删除条件',
                          onPressed: () =>
                              setState(() => _conditions.removeAt(i)),
                          icon: const Icon(Icons.delete_outline, size: 19),
                        ),
                      ],
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _availableFields.isEmpty ? null : _addCondition,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加条件'),
                ),
              ),
              const SizedBox(height: 4),
              _pickerRow('命中之后', _action?.label ?? '跟随范围默认', _pickAction),
              _priorityRow(theme),
              _hint(theme),
              if (problem != null && _conditions.isNotEmpty)
                _note(problem, theme.colorScheme.error),
              if (_canPreview) ...[
                _label('测试一下（单独看这条规则）'),
                _textField(_sampleController, '输入一条内容'),
                _preview(theme),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: theme.colorScheme.outline)),
        ),
        FilledButton(
          onPressed: _canSave ? _confirm : null,
          child: const Text('保存'),
        ),
      ],
    );
  }

  bool get _canPreview =>
      _conditions.isNotEmpty &&
      _conditions.every(
        (condition) =>
            condition.field.kind != FilterFieldKind.choice &&
            condition.field.kind != FilterFieldKind.toggle &&
            condition.op != FilterOp.between,
      );

  Widget _preview(ThemeData theme) {
    final sample = _sampleController.text.trim();
    if (sample.isEmpty || !_canSave) return const SizedBox.shrink();
    final engine = FilterEngine(FilterConfig(rules: [_draft]));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final target in _targets)
          _previewLine(engine, target, sample, theme),
      ],
    );
  }

  Widget _previewLine(
    FilterEngine engine,
    FilterTarget target,
    String sample,
    ThemeData theme,
  ) {
    final decision = engine.preview(
      target: target,
      sample: sample,
      videoContext: _videoContexts.isEmpty
          ? VideoContext.other
          : _videoContexts.first,
      dynamicContext: _dynamicContexts.isEmpty
          ? DynamicContext.main
          : _dynamicContexts.first,
    );
    return _note(
      '${target.label}：${decision.isHidden ? '会隐藏（${decision.reason}）' : '不会隐藏'}',
      decision.isHidden ? theme.colorScheme.error : theme.colorScheme.outline,
    );
  }

  Widget _hint(ThemeData theme) {
    final missing = FilterField.values
        .where((field) => field.userVisible)
        .where((field) => _targets.any((target) => !field.availableFor(target)))
        .toList(growable: false);
    if (missing.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final field in missing)
          _note(
            '「${field.label}」只能在 '
            '${kFilterScopes.where(field.availableFor).map((target) => target.label).join('、')} '
            '使用',
            theme.colorScheme.outline,
          ),
      ],
    );
  }

  Widget _priorityRow(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label('规则优先级'),
                _note(
                  _priority == 0
                      ? '同来源的规则数字越大越先命中；不填就是 0'
                      : '数值 $_priority：同来源里比 0 先命中',
                  theme.colorScheme.outline,
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _priority <= 0 ? null : () => setState(() => _priority--),
            icon: const Icon(Icons.remove_circle_outline, size: 20),
          ),
          Text('$_priority', style: const TextStyle(fontSize: 14)),
          IconButton(
            onPressed: _priority >= 99 ? null : () => setState(() => _priority++),
            icon: const Icon(Icons.add_circle_outline, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _pickerRow(String label, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(child: _label(label)),
            Flexible(
              child: Text(value, overflow: TextOverflow.ellipsis),
            ),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String hint, {
    bool digits = false,
  }) {
    return TextField(
      controller: controller,
      inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
      keyboardType: digits ? TextInputType.number : null,
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4, top: 10),
    child: Text(text, style: const TextStyle(fontSize: 13)),
  );

  Widget _note(String text, [Color? color]) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: color ?? Colors.grey),
    ),
  );
}

class _ConditionEditorDialog extends StatefulWidget {
  final FilterCondition initial;
  final List<FilterField> availableFields;

  const _ConditionEditorDialog({
    required this.initial,
    required this.availableFields,
  });

  @override
  State<_ConditionEditorDialog> createState() => _ConditionEditorDialogState();
}

class _ConditionEditorDialogState extends State<_ConditionEditorDialog> {
  late FilterField _field;
  late FilterOp _op;
  late bool _caseSensitive;
  late bool _matchOrig;
  late List<String> _options;
  final _valueController = TextEditingController();
  final _upperController = TextEditingController();

  FilterCondition get _condition => FilterCondition(
    field: _field,
    op: _op,
    values: _values,
    caseSensitive: _caseSensitive,
    matchOrig: _matchOrig,
  );

  List<String> get _values => switch (_field.kind) {
    FilterFieldKind.choice ||
    FilterFieldKind.toggle ||
    FilterFieldKind.list => _options,
    _ =>
      _op == FilterOp.between
          ? [_valueController.text.trim(), _upperController.text.trim()]
          : [_valueController.text.trim()],
  };

  String? get _problem => _condition.problem();

  @override
  void initState() {
    super.initState();
    final condition = widget.initial;
    _field = condition.field;
    _op = condition.op;
    _caseSensitive = condition.caseSensitive;
    _matchOrig = condition.matchOrig;
    _options = switch (_field.kind) {
      FilterFieldKind.choice ||
      FilterFieldKind.toggle ||
      FilterFieldKind.list => [...condition.values],
      _ => <String>[],
    };
    if (_op == FilterOp.between && condition.values.length > 1) {
      _valueController.text = condition.values.first;
      _upperController.text = condition.values[1];
    } else if (_field.kind != FilterFieldKind.choice &&
        _field.kind != FilterFieldKind.toggle &&
        _field.kind != FilterFieldKind.list) {
      _valueController.text = condition.values.isNotEmpty
          ? condition.values.first
          : '';
    }
    _valueController.addListener(_onChanged);
    _upperController.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _valueController.dispose();
    _upperController.dispose();
    super.dispose();
  }

  Future<void> _pickField() async {
    final fields = [...widget.availableFields];
    if (!fields.contains(_field)) fields.insert(0, _field);
    final field = await showDialog<FilterField>(
      context: context,
      builder: (context) => SelectDialog<FilterField>(
        title: '隐藏依据',
        value: _field,
        values: [for (final item in fields) (item, item.label)],
      ),
    );
    if (field == null) return;
    setState(() {
      _field = field;
      _op = allowedOps(field).first;
      _caseSensitive = false;
      _matchOrig = field == FilterField.dynText;
      _options = switch (field.kind) {
        FilterFieldKind.toggle => const ['1'],
        FilterFieldKind.choice => [FilterField.optionsFor(field).first.$1],
        _ => <String>[],
      };
      _valueController.clear();
      _upperController.clear();
    });
  }

  Future<void> _pickOp() async {
    final op = await showDialog<FilterOp>(
      context: context,
      builder: (context) => SelectDialog<FilterOp>(
        title: '怎么算命中',
        value: _op,
        values: [
          for (final item in allowedOps(_field)) (item, item.label),
        ],
      ),
    );
    if (op == null) return;
    setState(() {
      _op = op;
      if (op != FilterOp.between) _upperController.clear();
    });
  }

  Future<void> _pickOptions() async {
    final options = FilterField.optionsFor(_field);
    if (options.isEmpty) return;
    final selected = await showDialog<List<String>>(
      context: context,
      builder: (context) => _OptionDialog(
        title: _field.label,
        options: options,
        selected: _options,
        single: _field.kind == FilterFieldKind.toggle,
      ),
    );
    if (selected != null) setState(() => _options = selected);
  }

  Future<void> _pickUidSet() async {
    final selected = await showDialog<List<String>>(
      context: context,
      builder: (_) => _UidSetDialog(selected: _options),
    );
    if (selected != null) setState(() => _options = selected);
  }

  String get _valueLabel {
    if (_field.kind == FilterFieldKind.choice ||
        _field.kind == FilterFieldKind.toggle) {
      if (_options.isEmpty) return '还没选';
      return _options
          .map((value) => FilterField.optionLabel(_field, value))
          .join('、');
    }
    if (_field.kind == FilterFieldKind.list) {
      return _options.isEmpty ? '还没添加 UID' : '已添加 ${_options.length} 个';
    }
    if (_op == FilterOp.between) {
      final lower = _valueController.text.trim();
      final upper = _upperController.text.trim();
      return lower.isEmpty || upper.isEmpty ? '还没填' : '$lower ~ $upper';
    }
    final value = _valueController.text.trim();
    return value.isEmpty ? '还没填' : value;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final problem = _problem;
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints.tightFor(width: 390),
      title: const Text('条件'),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _pickerRow('隐藏依据', _field.label, _pickField),
              if (allowedOps(_field).length > 1)
                _pickerRow('条件', _op.label, _pickOp),
              const SizedBox(height: 8),
              _valueEditor(theme),
              _uidLengthPresets(theme),
              if (_field.kind == FilterFieldKind.text) ...[
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('区分大小写', style: theme.textTheme.bodyMedium),
                  value: _caseSensitive,
                  onChanged: (value) => setState(() => _caseSensitive = value),
                ),
              ],
              if (_field == FilterField.dynText) ...[
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('同时匹配转发原文', style: theme.textTheme.bodyMedium),
                  value: _matchOrig,
                  onChanged: (value) => setState(() => _matchOrig = value),
                ),
              ],
              if (problem != null && _valueLabel != '还没填')
                _note(problem, theme.colorScheme.error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: theme.colorScheme.outline)),
        ),
        FilledButton(
          onPressed: problem == null
              ? () => Navigator.of(context).pop(_condition)
              : null,
          child: const Text('确定'),
        ),
      ],
    );
  }

  /// UID 位数预设：位数和注册年代大致对应，但 16 位是 2022-05 之后的随机号段，
  /// 只能判断「在此之后」，分不出月份。
  static const _uidLengthPresetsData = <(String, FilterOp, String, String?)>[
    ('2009–2010（≤4 位）', FilterOp.lte, '4', null),
    ('2010–2013（5~6 位）', FilterOp.between, '5', '6'),
    ('2013–2015（7 位）', FilterOp.equals, '7', null),
    ('2015–2017（8 位）', FilterOp.equals, '8', null),
    ('2017–2020（9 位）', FilterOp.equals, '9', null),
    ('2020–2022.5（10 位）', FilterOp.equals, '10', null),
    ('2022.5 之后（16 位）', FilterOp.equals, '16', null),
  ];

  Widget _uidLengthPresets(ThemeData theme) {
    if (_field != FilterField.uidLength) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _note('快捷预设（按位数估算注册时间）', theme.colorScheme.outline),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in _uidLengthPresetsData)
                ActionChip(
                  label: Text(
                    preset.$1,
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () => setState(() {
                    _op = preset.$2;
                    _valueController.text = preset.$3;
                    _upperController.text = preset.$4 ?? '';
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _valueEditor(ThemeData theme) {
    if (_field.kind == FilterFieldKind.choice ||
        _field.kind == FilterFieldKind.toggle) {
      return _pickerRow('要求', _valueLabel, _pickOptions);
    }
    if (_field.kind == FilterFieldKind.list) {
      return _pickerRow('UID 列表', _valueLabel, _pickUidSet);
    }
    if (_op == FilterOp.between) {
      return Row(
        children: [
          Expanded(child: _textField(_valueController, '最小值', digits: true)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text('~', style: theme.textTheme.bodyMedium),
          ),
          Expanded(child: _textField(_upperController, '最大值', digits: true)),
        ],
      );
    }
    return _textField(
      _valueController,
      switch (_field) {
        FilterField.level => '0 到 6',
        FilterField.uidLength => '例如：9',
        FilterField.uid || FilterField.itemId => '例如：12345',
        _ =>
          _op == FilterOp.matches || _op == FilterOp.notMatches
              ? r'例如：剧透.+(第\d+集)?'
              : '要匹配的内容',
      },
      digits: _field.kind == FilterFieldKind.number,
    );
  }

  Widget _pickerRow(String label, String value, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 13)),
            ),
            Flexible(
              child: Text(value, overflow: TextOverflow.ellipsis),
            ),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String hint, {
    bool digits = false,
  }) {
    return TextField(
      controller: controller,
      inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
      keyboardType: digits ? TextInputType.number : null,
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _note(String text, [Color? color]) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: color ?? Colors.grey),
    ),
  );
}

class _UidSetDialog extends StatefulWidget {
  final List<String> selected;

  const _UidSetDialog({required this.selected});

  @override
  State<_UidSetDialog> createState() => _UidSetDialogState();
}

class _UidSetDialogState extends State<_UidSetDialog> {
  late final Set<String> _selected = {...widget.selected};
  final _input = TextEditingController();

  void _add() {
    final uid = int.tryParse(_input.text.trim());
    if (uid == null || uid <= 0) {
      SmartDialog.showToast('请输入正整数 UID');
      return;
    }
    setState(() => _selected.add('$uid'));
    _input.clear();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('UID 集合'),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _add(),
                      decoration: const InputDecoration(
                        labelText: 'UID',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _add, child: const Text('添加')),
                ],
              ),
              const SizedBox(height: 8),
              if (_selected.isEmpty)
                _note('还没有 UID，输入一个后点「添加」', theme.colorScheme.outline),
              for (final uid in _selected)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(uid),
                  trailing: IconButton(
                    tooltip: '删除 $uid',
                    onPressed: () => setState(() => _selected.remove(uid)),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: theme.colorScheme.outline)),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(context).pop(_selected.toList()),
          child: const Text('确定'),
        ),
      ],
    );
  }

  Widget _note(String text, [Color? color]) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: color ?? Colors.grey),
    ),
  );
}

/// 认证状态、大会员类型这类固定选项，用勾选代替让用户写编号。
class _OptionDialog extends StatefulWidget {
  final String title;
  final List<(String, String)> options;
  final List<String> selected;
  final bool single;

  const _OptionDialog({
    required this.title,
    required this.options,
    required this.selected,
    required this.single,
  });

  @override
  State<_OptionDialog> createState() => _OptionDialogState();
}

class _OptionDialogState extends State<_OptionDialog> {
  late final Set<String> _selected = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (code, label) in widget.options)
                CheckboxListTile(
                  dense: true,
                  title: Text(label, style: theme.textTheme.bodyMedium),
                  value: _selected.contains(code),
                  onChanged: (value) => setState(() {
                    if (widget.single) {
                      _selected
                        ..clear()
                        ..add(code);
                    } else if (value ?? false) {
                      _selected.add(code);
                    } else {
                      _selected.remove(code);
                    }
                  }),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: theme.colorScheme.outline)),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(context).pop(_selected.toList()),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
