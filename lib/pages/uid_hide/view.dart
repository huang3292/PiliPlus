import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart';
import 'package:PiliPlus/common/widgets/stateful_builder.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_rule.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_store.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide StatefulBuilder;

class UidHidePage extends StatefulWidget {
  const UidHidePage({super.key});

  @override
  State<UidHidePage> createState() => _UidHidePageState();
}

class _UidHidePageState extends State<UidHidePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _store = UidHideStore.instance;

  @override
  void initState() {
    super.initState();
    _store.load();
    _tabController = TabController(
      length: UidHideScene.values.length,
      vsync: this,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('本地隐藏'),
        actions: [
          Obx(
            () => IconButton(
              tooltip: _store.disabled ? '启用本地隐藏规则' : '一键暂时禁用全部本功能规则',
              icon: Icon(
                _store.disabled
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: () => _store.setDisabled(!_store.disabled),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          TabBar(
            controller: _tabController,
            tabs: UidHideScene.values.map((e) => Tab(text: e.label)).toList(),
          ),
          Expanded(
            child: tabBarView(
              controller: _tabController,
              children: UidHideScene.values
                  .map((e) => _SceneTab(key: PageStorageKey(e), scene: e))
                  .toList(),
            ),
          ),
        ],
      ),
      fab: FloatingActionButton(
        onPressed: _showAddDialog,
        child: const Icon(Icons.add),
      ),
    );
  }

  void _showAddDialog() {
    var matchType = UidHideMatchType.equals;
    var action = UidHideAction.defaultAction;
    final controller = TextEditingController();
    showConfirmDialog(
      context: context,
      title: const Text('添加隐藏规则'),
      content: StatefulBuilder(
        builder: (context, setState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<UidHideMatchType>(
                segments: const [
                  ButtonSegment(
                    value: UidHideMatchType.equals,
                    label: Text('UID等于'),
                  ),
                  ButtonSegment(
                    value: UidHideMatchType.length,
                    label: Text('UID长度'),
                  ),
                ],
                selected: {matchType},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => setState(
                  () => matchType = selection.first,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                autofocus: true,
                controller: controller,
                keyboardType: .number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: matchType == UidHideMatchType.equals
                      ? 'UID'
                      : '位数（1~20）',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              _ActionDropdown(
                actions: UidHideAction.values,
                value: action,
                scene: UidHideScene.values[_tabController.index],
                onChanged: (value) => setState(() => action = value),
              ),
            ],
          );
        },
      ),
      onConfirm: () {
        final text = controller.text.trim();
        if (text.isEmpty) {
          SmartDialog.showToast('请输入内容');
          return;
        }
        final scene = UidHideScene.values[_tabController.index];
        if (matchType == UidHideMatchType.equals) {
          _store.addUser(text).then((changed) {
            SmartDialog.showToast(changed ? '已添加到三个分区' : '该UID已存在');
          });
        } else {
          final length = int.tryParse(text);
          if (normalizeLength(length) == null) {
            SmartDialog.showToast('位数需为 1~20');
            return;
          }
          _store
              .addRule(
                scene,
                UidHideRule.forLength(length!, action),
              )
              .then((changed) {
                SmartDialog.showToast(changed ? '添加成功' : '相同规则已存在');
              });
        }
      },
    );
  }
}

class _SceneTab extends StatelessWidget {
  const _SceneTab({super.key, required this.scene});

  final UidHideScene scene;

  @override
  Widget build(BuildContext context) {
    final store = UidHideStore.instance;
    return ViewSafeArea.bottom(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildDefaultSelector(context, store)),
          Obx(
            () {
              final rules = store.rulesOf(scene);
              if (rules.isEmpty) {
                return SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        '暂无规则',
                        style: TextTheme.of(context).bodyMedium,
                      ),
                    ),
                  ),
                );
              }
              return SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) =>
                      _buildRuleTile(context, store, rules[index]),
                  childCount: rules.length,
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDefaultSelector(BuildContext context, UidHideStore store) {
    return Obx(
      () => ListTile(
        title: const Text('默认隐藏方式'),
        subtitle: const Text('「按照默认隐藏」的细则规则采用此设置'),
        trailing: _ActionDropdown(
          actions: UidHideAction.realActions,
          value: store.defaultActionOf(scene),
          scene: scene,
          onChanged: (action) => store.setDefaultAction(scene, action),
        ),
      ),
    );
  }

  Widget _buildRuleTile(
    BuildContext context,
    UidHideStore store,
    UidHideRule rule,
  ) {
    final title = rule.matchType == UidHideMatchType.equals
        ? 'UID ${rule.uid}'
        : 'UID长度 ${rule.length} 位';
    return ListTile(
      title: Text(title),
      subtitle: Text('隐藏方式：${rule.action.label}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ActionDropdown(
            actions: UidHideAction.values,
            value: rule.action,
            scene: scene,
            onChanged: (action) => store.addRule(
              scene,
              rule.matchType == UidHideMatchType.equals
                  ? UidHideRule.forUid(rule.uid!, action)
                  : UidHideRule.forLength(rule.length!, action),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (value) => _onMenuSelected(store, rule, value),
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'remove', child: Text('删除本条规则')),
              PopupMenuItem(value: 'removeUser', child: Text('删除该用户全部规则')),
            ],
          ),
        ],
      ),
    );
  }

  void _onMenuSelected(UidHideStore store, UidHideRule rule, String value) {
    switch (value) {
      case 'remove':
        store.removeRule(scene, rule);
      case 'removeUser':
        if (rule.matchType != UidHideMatchType.equals) {
          SmartDialog.showToast('仅「UID等于」规则支持删除该用户全部规则');
          return;
        }
        store.removeUser(rule.uid!);
    }
  }
}

class _ActionDropdown extends StatelessWidget {
  const _ActionDropdown({
    required this.actions,
    required this.value,
    required this.scene,
    required this.onChanged,
  });

  final List<UidHideAction> actions;
  final UidHideAction value;
  final UidHideScene scene;
  final ValueChanged<UidHideAction> onChanged;

  String _label(BuildContext context, UidHideAction action) {
    if (action != UidHideAction.defaultAction) {
      return action.label;
    }
    final actual = UidHideStore.instance.defaultActionOf(scene);
    return '${action.label}（当前=${actual.label}）';
  }

  @override
  Widget build(BuildContext context) {
    return DropdownButton<UidHideAction>(
      value: value,
      underline: const SizedBox.shrink(),
      isDense: true,
      items: actions
          .map(
            (action) => DropdownMenuItem(
              value: action,
              child: Text(_label(context, action)),
            ),
          )
          .toList(),
      onChanged: (action) {
        if (action != null) {
          onChanged(action);
        }
      },
    );
  }
}
