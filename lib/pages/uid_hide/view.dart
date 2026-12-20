import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_rule.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_store.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_sync.dart';

class UidHidePage extends StatefulWidget {
  const UidHidePage({super.key});

  @override
  State<UidHidePage> createState() => _UidHidePageState();
}

class _UidHidePageState extends State<UidHidePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('本地隐藏'),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync_outlined),
            tooltip: '同步黑名单',
            onPressed: _showSyncSheet,
          ),
          Obx(() {
            UidHideStore.instance.revision.value;
            final disabled = UidHideStore.instance.data.disabled;
            return IconButton(
              icon: Icon(
                disabled ? Icons.play_circle_outline : Icons.pause_circle_outline,
              ),
              tooltip: disabled ? '恢复' : '暂时禁用',
              onPressed: () => UidHideStore.instance.setDisabled(!disabled),
            );
          }),
        ],
      ),
      body: Column(
        children: [
          TabBar(
            controller: _tabController,
            tabs: UidHideScene.values.map((e) => Tab(text: e.label)).toList(),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: UidHideScene.values.map(_buildList).toList(),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddDialog,
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildList(UidHideScene scene) {
    return Obx(() {
      UidHideStore.instance.revision.value;
      final rules = UidHideStore.instance.data.rules
          .where((e) => e.scene == scene)
          .toList();
      if (rules.isEmpty) {
        return Center(
          child: Text('暂无${scene.label}隐藏规则，点击右下角 + 添加'),
        );
      }
      return ListView.builder(
        itemCount: rules.length,
        itemBuilder: (_, i) => _buildRuleTile(rules[i]),
      );
    });
  }

  Widget _buildRuleTile(UidHideRule rule) {
    return ListTile(
      leading: const Icon(Icons.person_off_outlined),
      title: Text(rule.displayValue),
      subtitle: Text('动作：${rule.action.label}（点击修改）'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: rule.enabled,
            onChanged: (v) => UidHideStore.instance.setRuleEnabled(rule, v),
          ),
          PopupMenuButton<String>(
            tooltip: '更多操作',
            onSelected: (value) {
              if (value == 'single') {
                UidHideStore.instance.removeRule(rule);
              } else if (value == 'all') {
                UidHideStore.instance.removeTarget(rule);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'single', child: Text('仅删除此范围规则')),
              PopupMenuItem(value: 'all', child: Text('删除该目标全部范围规则')),
            ],
          ),
        ],
      ),
      onTap: () => _showActionSheet(rule),
    );
  }

  void _showActionSheet(UidHideRule rule) {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: UidHideAction.values.map((action) {
            return ListTile(
              title: Text(action.label),
              selected: rule.action == action,
              onTap: () {
                UidHideStore.instance.setRuleAction(rule, action);
                Navigator.pop(context);
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showAddDialog() {
    final formKey = GlobalKey<FormState>();
    var matchType = UidHideMatchType.equals;
    var action = UidHideAction.hide;
    var value = '';

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            return AlertDialog(
              title: const Text('添加隐藏规则'),
              content: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<UidHideMatchType>(
                      initialValue: matchType,
                      items: UidHideMatchType.values
                          .map(
                            (e) => DropdownMenuItem(
                              value: e,
                              child: Text(e.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => matchType = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      autofocus: true,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: matchType == UidHideMatchType.equals
                            ? 'UID'
                            : 'UID 位数（如 16）',
                      ),
                      onChanged: (v) => value = v,
                      validator: (v) {
                        if (v == null || v.isEmpty) return '请输入内容';
                        if (matchType == UidHideMatchType.equals) {
                          if (UidHideRule.normalizeUid(v).isEmpty) {
                            return '请输入纯数字 UID';
                          }
                        } else {
                          if (UidHideRule.normalizeLength(v).isEmpty) {
                            return '位数需为 1~20';
                          }
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<UidHideAction>(
                      initialValue: action,
                      items: UidHideAction.values
                          .map(
                            (e) => DropdownMenuItem(
                              value: e,
                              child: Text(e.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => action = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '将同时在 评论 / 视频 / 动态 三个范围各生成一条规则，之后可分别开关或修改动作。',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () {
                    if (formKey.currentState?.validate() ?? false) {
                      UidHideStore.instance.addTarget(
                        value: value,
                        matchType: matchType,
                        action: action,
                      );
                      Navigator.pop(ctx);
                      SmartDialog.showToast('已添加，三场景生效');
                    }
                  },
                  child: const Text('添加'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showSyncSheet() {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('推送到 B 站黑名单'),
              onTap: () async {
                Navigator.pop(context);
                final res = await UidHideSync.run(UidHideSyncMode.push);
                SmartDialog.showToast(res.message);
              },
            ),
            ListTile(
              title: const Text('从 B 站黑名单导入'),
              onTap: () async {
                Navigator.pop(context);
                final res = await UidHideSync.run(UidHideSyncMode.pull);
                SmartDialog.showToast(res.message);
              },
            ),
            ListTile(
              title: const Text('双向同步'),
              onTap: () async {
                Navigator.pop(context);
                final res = await UidHideSync.run(UidHideSyncMode.both);
                SmartDialog.showToast(res.message);
              },
            ),
          ],
        ),
      ),
    );
  }
}
