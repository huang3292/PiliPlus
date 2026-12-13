import 'dart:convert';

import 'package:PiliPlus/pages/filter_rules/conflict.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/filter/filter_presets.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 规则页管理的范围。弹幕走 B 站服务端的屏蔽规则（uid 还是哈希过的），
/// 不在这个列表里，以后单独设计；搜索结果暂时没有接入判定。
const List<FilterTarget> kFilterScopes = [
  FilterTarget.reply,
  FilterTarget.video,
  FilterTarget.dyn,
];

/// 只是 [FilterStore] 的一份可观察快照：真正写数据的一律走 FilterStore，
/// 所以从评论长按里加的规则也能立刻出现在这里。
class FilterRulesController extends GetxController {
  final rules = <FilterRule>[].obs;

  /// 内置预设：代码里固定，只可停用，不进 [rules]，也不写进 filterRules。
  final presets = <FilterRule>[].obs;
  final exempts = <FilterExempt>[].obs;
  final display = <FilterTarget, FilterAction>{}.obs;
  final notes = <String>[].obs;

  @override
  void onInit() {
    super.onInit();
    FilterStore.revision.addListener(_sync);
    _sync();
  }

  @override
  void onClose() {
    FilterStore.revision.removeListener(_sync);
    super.onClose();
  }

  void _sync() {
    final config = FilterStore.config;
    rules.value = config.rules;
    presets.value = config.presetRules;
    exempts.value = FilterStore.activeExempts;
    display.value = config.display;
    notes.value = config.warnings;
  }

  List<FilterRule> rulesFor(FilterTarget target) => rules
      .where((rule) => rule.targets.contains(target))
      .toList(growable: false);

  List<FilterRule> presetsFor(FilterTarget target) => presets
      .where((rule) => rule.targets.contains(target))
      .toList(growable: false);

  /// 预设的显示名。规则摘要是「条件+阈值」，拿来当标题看不出原来是什么开关。
  String presetLabel(int id) {
    for (final preset in FilterPresets.all) {
      if (preset.id == id) return preset.label;
    }
    return '内置预设 $id';
  }

  Future<void> togglePreset(FilterRule rule, bool enabled) =>
      FilterStore.setPresetEnabled(rule.id, enabled);

  FilterAction actionFor(FilterTarget target) =>
      display[target] ?? target.defaultAction;

  int nextId() => FilterStore.nextId();

  Future<void> upsert(FilterRule rule) => FilterStore.upsert(rule);

  Future<void> remove(FilterRule rule) async {
    await FilterStore.remove(rule);
    SmartDialog.showToast('已删除');
  }

  Future<void> toggle(FilterRule rule, bool enabled) =>
      FilterStore.toggle(rule, enabled);

  Future<void> setAction(FilterTarget target, FilterAction? action) =>
      FilterStore.setAction(target, action);

  Future<void> setOfficialTargets(Set<FilterTarget> targets) =>
      FilterStore.setOfficialTargets(targets);

  Future<void> setLocalTargets(Set<FilterTarget> targets) =>
      FilterStore.setLocalTargets(targets);

  Future<void> removeExempt(FilterExempt exempt) =>
      FilterStore.removeExempt(exempt.uid);

  Future<void> exemptUid(int uid, {String name = ''}) async {
    await FilterStore.exemptUid(uid, name: name);
    SmartDialog.showToast('已加入例外名单');
  }

  /// 导入 JSON 文件：同一条规则不重复添加，换账号登录时可以直接合并。
  Future<void> importConfig(BuildContext context, Map json) async {
    final incoming = FilterConfig.fromJson(json);
    final officialOwnerMatches =
        incoming.officialAccountMid == Accounts.main.mid;
    final incomingOfficial = officialOwnerMatches
        ? incoming.officialBlacklist
        : const <FilterExempt>[];
    if (incoming.rules.isEmpty &&
        incoming.exempts.isEmpty &&
        incomingOfficial.isEmpty) {
      throw Exception('文件里没有可用于当前账号的规则');
    }
    final conflicts = FilterStore.activeExempts.where(
      (entry) =>
          incoming.rules.any((rule) => rule.targetsUid(entry.uid)) ||
          incomingOfficial.any((item) => item.uid == entry.uid),
    );
    if (!await confirmExemptConflicts(context, conflicts, action: '导入这些隐藏规则')) {
      return;
    }
    final merged = [...rules];
    final known = merged.map(_signature).toSet();
    final ruleCount = rules.length;
    var id = nextId();
    for (final rule in incoming.rules) {
      if (known.add(_signature(rule))) {
        merged.add(
          FilterRule(
            id: id++,
            enabled: rule.enabled,
            targets: rule.targets,
            conditions: rule.conditions,
            action: rule.action,
            source: rule.source,
            videoContexts: rule.videoContexts,
            dynamicContexts: rule.dynamicContexts,
            priority: rule.priority,
          ),
        );
      }
    }
    final mergedExempts = [...FilterStore.config.exempts];
    final knownUids = FilterStore.activeExempts.map((e) => e.uid).toSet();
    var importedExemptCount = 0;
    for (final exempt in incoming.exempts) {
      if (exempt.accountMid != null && exempt.accountMid != Accounts.main.mid) {
        continue;
      }
      if (knownUids.add(exempt.uid)) {
        mergedExempts.add(
          FilterExempt(
            id: id++,
            uid: exempt.uid,
            name: exempt.name,
            accountMid: Accounts.main.mid,
          ),
        );
        importedExemptCount++;
      }
    }
    final mergedOfficial = [...FilterStore.config.officialBlacklist];
    final knownOfficial = mergedOfficial.map((entry) => entry.uid).toSet();
    for (final entry in incomingOfficial) {
      if (knownOfficial.add(entry.uid)) {
        mergedOfficial.add(
          FilterExempt(id: id++, uid: entry.uid, name: entry.name),
        );
      }
    }
    final display = {...FilterStore.config.display};
    incoming.display.forEach((target, action) => display[target] ??= action);

    final importedRules = merged.length - ruleCount;
    final importedExempts = importedExemptCount;
    await FilterStore.save(
      FilterConfig(
        rules: merged,
        exempts: mergedExempts,
        officialBlacklist: mergedOfficial,
        officialAccountMid: incomingOfficial.isEmpty
            ? FilterStore.config.officialAccountMid
            : Accounts.main.mid,
        display: display,
        officialTargets: FilterStore.config.officialTargets,
        localTargets: FilterStore.config.localTargets,
        legacySnapshot: FilterStore.config.legacySnapshot,
        warnings: [
          ...FilterStore.config.warnings,
          ...incoming.warnings,
          if (incoming.officialBlacklist.isNotEmpty && !officialOwnerMatches)
            '文件里的官方黑名单属于其他账号，已跳过',
          if (incoming.display.isNotEmpty) '导入文件里的显示方式只补了没设置过的范围',
        ],
      ),
    );
    SmartDialog.showToast('新增了 $importedRules 条规则、$importedExempts 条例外');
  }

  static List<String>? _contextNames<T extends Enum>(Set<T>? values) {
    if (values == null) return null;
    final list = values.toList()..sort((a, b) => a.index - b.index);
    return [for (final value in list) value.name];
  }

  static String _signature(FilterRule rule) => jsonEncode({
    'on': rule.enabled,
    'targets': [
      for (final target
          in rule.targets.toList()..sort((a, b) => a.index - b.index))
        target.name,
    ],
    'conditions': [for (final condition in rule.conditions) condition.toJson()],
    'action': rule.action?.name,
    'source': rule.source.name,
    'videoContexts': _contextNames(rule.videoContexts),
    'dynamicContexts': _contextNames(rule.dynamicContexts),
    'priority': rule.priority,
  });
}
