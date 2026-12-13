import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/export_import.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/pages/filter_rules/blacklist_sync.dart';
import 'package:PiliPlus/pages/filter_rules/conflict.dart';
import 'package:PiliPlus/pages/filter_rules/controller.dart';
import 'package:PiliPlus/pages/filter_rules/default_settings.dart';
import 'package:PiliPlus/pages/filter_rules/rule_editor.dart';
import 'package:PiliPlus/pages/filter_rules/whitelist_import.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/filter/filter_debug.dart';
import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 本地隐藏规则：一条规则 = 若干「且」关系的条件，命中后按范围设置显示成
/// 占位卡片、折叠条或直接移除；最后一个标签页放例外名单，用来救被误伤的人。
class FilterRulesPage extends StatefulWidget {
  const FilterRulesPage({super.key});

  @override
  State<FilterRulesPage> createState() => _FilterRulesPageState();
}

class _FilterRulesPageState extends State<FilterRulesPage>
    with SingleTickerProviderStateMixin {
  final FilterRulesController _controller = Get.put(FilterRulesController());
  late final TabController _tabController;

  static const _scopes = kFilterScopes;

  @override
  void initState() {
    super.initState();
    final target = Get.arguments;
    final initialIndex = target is FilterTarget ? _scopes.indexOf(target) : -1;
    _tabController = TabController(
      length: _scopes.length + 1,
      initialIndex: initialIndex < 0 ? 0 : initialIndex,
      vsync: this,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  bool get _onExemptTab => _tabController.index == _scopes.length;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('本地隐藏'),
        actions: [
          IconButton(
            tooltip: '默认隐藏设置',
            icon: const Icon(Icons.tune),
            onPressed: () => showDefaultHideSettingsDialog(context),
          ),
          IconButton(
            tooltip: '名单同步',
            icon: const Icon(Icons.sync),
            onPressed: () => Get.to(() => const BlacklistSyncPage()),
          ),
          PopupMenuButton<int>(
            tooltip: '更多',
            onSelected: (value) {
              if (value == 0) _showBlacklistScope();
              if (value == 1) _showDiagnostics();
              if (value == 2) showWhitelistImportDialog(context);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 0, child: Text('黑名单作用范围')),
              PopupMenuItem(value: 1, child: Text('判定诊断（调试）')),
              PopupMenuItem(value: 2, child: Text('从关注/粉丝导入例外')),
            ],
          ),
          IconButton(
            tooltip: '导入/导出规则',
            icon: const Icon(Icons.import_export),
            onPressed: () => showImportExportDialog<Map>(
              context,
              title: '隐藏规则',
              localFileName: () => 'filterRules',
              onExport: () =>
                  Utils.jsonEncoder.convert(FilterStore.config.toJson()),
              onImport: (json) => _controller.importConfig(context, json),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: [
            for (final target in _scopes) Tab(text: target.label),
            const Tab(text: '例外'),
          ],
        ),
      ),
      body: Obx(
        () => TabBarView(
          controller: _tabController,
          children: [
            for (final target in _scopes) _ruleList(target, theme),
            _exemptList(theme),
          ],
        ),
      ),
      fab: FloatingActionButton(
        tooltip: '添加',
        onPressed: () => _onExemptTab ? _addExempt() : _add(),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _ruleList(FilterTarget target, ThemeData theme) {
    final presets = _controller.presetsFor(target);
    final rules = _controller.rulesFor(target);
    return Column(
      children: [
        _notes(theme),
        _displayRow(target, theme),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (presets.isNotEmpty) ...[
                _section(
                  '内置预设',
                  '作者原来散落在设置页的隐藏开关，已并入这里。只能停用，'
                      '不需要了也不要删——删不掉正是为了升级后不丢功能',
                  theme,
                ),
                for (final rule in presets) _presetTile(rule, target, theme),
              ],
              _section(
                '我的规则',
                rules.isEmpty ? '还没有规则，点右下角加一条' : null,
                theme,
              ),
              for (final rule in rules) _ruleTile(rule, target, theme),
            ],
          ),
        ),
      ],
    );
  }

  Widget _section(String title, String? hint, ThemeData theme) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              hint,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.outline,
              ),
            ),
          ),
      ],
    ),
  );

  /// 预设没有编辑/删除入口：它代表一个固定的判定，只能整体停用。
  Widget _presetTile(FilterRule rule, FilterTarget target, ThemeData theme) =>
      ListTile(
        title: Text(
          _controller.presetLabel(rule.id),
          style: theme.textTheme.bodyMedium,
        ),
        subtitle: Text(
          '${rule.summary} · ${_scopeText(rule, target)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Switch(
          value: rule.enabled,
          onChanged: (value) async {
            await _controller.togglePreset(rule, value);
            SmartDialog.showToast(value ? '已启用' : '已停用');
          },
        ),
        onTap: () => _showPresetInfo(rule, target),
      );

  Widget _ruleTile(FilterRule rule, FilterTarget target, ThemeData theme) =>
      ListTile(
        title: Text(rule.summary, style: theme.textTheme.bodyMedium),
        subtitle: Text(_scopeText(rule, target)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: rule.enabled,
              onChanged: (value) => _controller.toggle(rule, value),
            ),
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _edit(rule),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () => showConfirmDialog(
                context: context,
                title: const Text('确定删除该规则？'),
                onConfirm: () => _controller.remove(rule),
              ),
            ),
          ],
        ),
        onTap: () => _edit(rule),
      );

  /// 阈值预设的条件是固定的（沿用升级前的档位），想用别的档位就自己建一条规则。
  void _showPresetInfo(FilterRule rule, FilterTarget target) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_controller.presetLabel(rule.id)),
        content: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('判定条件：${rule.summary}'),
              const SizedBox(height: 6),
              Text('生效位置：${_scopeText(rule, target)}'),
              const SizedBox(height: 6),
              const Text(
                '内置预设是作者原有隐藏开关的直接对应，只能停用不能删除；'
                '想用别的阈值，可以回列表自己加一条同样的规则。',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  /// 每个范围各自的默认显示方式。
  Widget _displayRow(FilterTarget target, ThemeData theme) {
    final action = _controller.actionFor(target);
    return ListTile(
      dense: true,
      title: Text('命中后怎么显示', style: theme.textTheme.bodyMedium),
      subtitle: Text(
        '${target.label}：${action.label}',
        style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
      ),
      trailing: const Icon(Icons.unfold_more, size: 20),
      onTap: () async {
        final picked = await showDialog<FilterAction>(
          context: context,
          builder: (context) => SelectDialog<FilterAction>(
            title: '${target.label}命中之后',
            value: action,
            values: [
              for (final item in FilterAction.values) (item, item.label),
            ],
          ),
        );
        if (picked == null) return;
        _controller.setAction(target, picked);
        SmartDialog.showToast('已改为${picked.label}');
      },
    );
  }

  Widget _notes(ThemeData theme) {
    final notes = _controller.notes;
    if (notes.isEmpty) return const SizedBox.shrink();
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final note in notes)
              Text(
                note,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _exemptList(ThemeData theme) {
    final exempts = _controller.exempts;
    if (exempts.isEmpty) {
      return _empty('例外名单里的人永远不会被隐藏，用来救误伤', theme);
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: exempts.length,
      itemBuilder: (context, index) {
        final exempt = exempts[index];
        return ListTile(
          title: Text(
            exempt.name.isEmpty ? 'UID ${exempt.uid}' : exempt.name,
            style: theme.textTheme.bodyMedium,
          ),
          subtitle: Text('UID ${exempt.uid}'),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () {
              final hits = _controller.rules
                  .where((rule) => rule.enabled && rule.targetsUid(exempt.uid))
                  .length;
              final official = FilterStore.activeOfficialBlacklist.any(
                (entry) => entry.uid == exempt.uid,
              );
              showConfirmDialog(
                context: context,
                title: Text(
                  hits > 0 || official
                      ? '移出后他会重新被${hits > 0 ? ' $hits 条规则' : ''}'
                            '${official ? '${hits > 0 ? '和' : ''}B 站黑名单' : ''}隐藏'
                      : '确定移出例外名单？',
                ),
                onConfirm: () {
                  _controller.removeExempt(exempt);
                  SmartDialog.showToast('已移除');
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _empty(String text, ThemeData theme) => Center(
    child: Text(text, style: TextStyle(color: theme.colorScheme.outline)),
  );

  /// 当前标签之外还勾了哪些范围，一并显示出来，避免规则“看起来不在这里”。
  String _scopeText(FilterRule rule, FilterTarget current) {
    final others = rule.targets
        .where((target) => target != current)
        .map((target) => target.label)
        .join('、');
    final scopes = [current.label, if (others.isNotEmpty) others].join('、');
    final video = rule.targets.contains(FilterTarget.video)
        ? ' · 视频场景：${_contextLabels(rule.videoContexts, VideoContext.values, (value) => value.label)}'
        : '';
    final dynamic = rule.targets.contains(FilterTarget.dyn)
        ? ' · 动态场景：${_contextLabels(rule.dynamicContexts, DynamicContext.values, (value) => value.label)}'
        : '';
    return '范围：$scopes'
        '$video'
        '$dynamic'
        ' · ${rule.actionLabel}'
        '${rule.priority == 0 ? '' : ' · 优先级 ${rule.priority}'}'
        '${rule.enabled ? '' : '（已停用）'}';
  }

  String _contextLabels<T extends Enum>(
    Set<T>? values,
    List<T> all,
    String Function(T) label,
  ) {
    if (values == null) return '全部';
    return [
      for (final value in all)
        if (values.contains(value)) label(value),
    ].join('、');
  }

  /// B 站黑名单镜像和应用本地黑名单，各自选作用范围。
  Future<void> _showBlacklistScope() async {
    final official = {...FilterStore.config.officialTargets};
    final local = {...FilterStore.config.localTargets};
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, modalSetState) {
          Widget group(
            String title,
            Set<FilterTarget> selected,
            String hint,
          ) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 13)),
              for (final target in kFilterScopes)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: selected.contains(target),
                  title: Text(target.label),
                  onChanged: (value) => modalSetState(() {
                    if (value == true) {
                      selected.add(target);
                    } else {
                      selected.remove(target);
                    }
                  }),
                ),
              Text(
                hint,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ],
          );
          return AlertDialog(
            title: const Text('黑名单作用范围'),
            content: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    group(
                      'B 站黑名单（同步来的镜像）',
                      official,
                      '只影响镜像名单，默认三个范围都生效。',
                    ),
                    const Divider(),
                    group(
                      '本地黑名单（应用自己记的）',
                      local,
                      '不分账号，和上面的镜像各管各的。',
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: official.isEmpty && local.isEmpty
                    ? null
                    : () => Navigator.of(context).pop(true),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    if (saved != true) return;
    await _controller.setOfficialTargets(official);
    await _controller.setLocalTargets(local);
    SmartDialog.showToast('已保存黑名单作用范围');
  }

  /// 诊断：确认「缺字段」没有造成大面积漏藏。
  Future<void> _showDiagnostics() async {
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, modalSetState) => AlertDialog(
          title: const Text('判定诊断'),
          content: Material(
            type: MaterialType.transparency,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: FilterDebug.enabled,
                    title: const Text('记录判定日志'),
                    subtitle: const Text('只在内存里统计，重启后清空；关闭时不消耗性能'),
                    onChanged: (value) {
                      FilterDebug.enabled = value;
                      if (!value) FilterDebug.reset();
                      modalSetState(() {});
                    },
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: FilterLog.enabled,
                    title: const Text('输出运行日志'),
                    subtitle: const Text(
                      '每次判定打一行：命中哪条规则、没命中因为什么。所有包都能开，'
                      '开关会记到配置文件，10 分钟后自动关',
                    ),
                    onChanged: (value) async {
                      await FilterLog.setEnabled(value, verbose: value);
                      if (context.mounted) modalSetState(() {});
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    FilterDebug.enabled
                        ? FilterDebug.report()
                        : '打开后继续浏览，再回来这里看统计。',
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (FilterDebug.enabled &&
                      FilterDebug.stats.recent.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Text('最近命中', style: TextStyle(fontSize: 12)),
                    for (final entry in FilterDebug.stats.recent.take(10))
                      Text(
                        entry.line,
                        style: TextStyle(
                          fontSize: 11,
                          color: entry.isMissing
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.outline,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                FilterDebug.reset();
                modalSetState(() {});
              },
              child: const Text('清空统计'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }

  void _add() {
    final target = _scopes[_tabController.index];
    final field = target.fields.first;
    showRuleEditorDialog(
      context,
      rule: FilterRule(
        id: _controller.nextId(),
        targets: {target},
        conditions: [
          FilterCondition(
            field: field,
            op: allowedOps(field).first,
            values: const [''],
          ),
        ],
        videoContexts: target == FilterTarget.video
            ? {...FilterStore.defaults.videoContexts}
            : null,
        dynamicContexts: target == FilterTarget.dyn
            ? {...FilterStore.defaults.dynamicContexts}
            : null,
      ),
      onSave: (rule) {
        _saveRule(rule);
      },
    );
  }

  Future<void> _saveRule(FilterRule rule) async {
    final conflicts = FilterStore.activeExempts.where(
      (entry) => rule.targetsUid(entry.uid),
    );
    if (!await confirmExemptConflicts(
      context,
      conflicts,
      action: '这条规则',
    )) {
      return;
    }
    await _controller.upsert(rule);
    SmartDialog.showToast('已保存');
  }

  void _edit(FilterRule rule) {
    showRuleEditorDialog(
      context,
      rule: rule,
      onSave: (next) => _saveRule(next),
    );
  }

  void _addExempt() async {
    var text = '';
    final ok = await showConfirmDialog(
      context: context,
      title: const Text('加入例外名单'),
      content: TextField(
        autofocus: true,
        textInputAction: TextInputAction.done,
        keyboardType: TextInputType.number,
        onChanged: (value) => text = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          labelText: 'UID',
          border: OutlineInputBorder(),
        ),
      ),
    );
    if (!ok) return;
    final uid = int.tryParse(text);
    if (uid == null || uid <= 0) {
      SmartDialog.showToast('请输入 UID');
      return;
    }
    final hits = _controller.rules
        .where((rule) => rule.enabled && rule.targetsUid(uid))
        .length;
    final official = FilterStore.activeOfficialUids.contains(uid);
    if (hits > 0 || official) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('这个 UID 正在被隐藏'),
          content: Material(
            type: MaterialType.transparency,
            child: Text(
              '加入例外名单后，他会被 $hits 条规则'
              '${official ? (hits > 0 ? '和 B 站黑名单' : 'B 站黑名单') : ''}'
              '放行。例外永远优先于规则和黑名单。',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('仍然加入例外'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }
    await _controller.exemptUid(uid);
  }
}
