import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_rule.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

/// 本地隐藏规则存储（仅阶段 A 的 UID 规则）。
///
/// 数据单独存在 Setting box 的 `uidHideConfig` 键，不写作者已有设置项。
class UidHideStore {
  UidHideStore._();

  static final UidHideStore instance = UidHideStore._();

  static const String _storageKey = 'uidHideConfig';
  static final Box _setting = GStorage.setting;

  /// 任意改动后自增，UI 用 Obx 监听即可刷新。
  final RxInt revision = 0.obs;

  UidHideRuleSet? _data;
  final Set<String> _loggedHits = {};

  UidHideRuleSet get data {
    if (_data case final data?) return data;
    final raw = _setting.get(_storageKey);
    return _data = UidHideRuleSet.decode(raw is String ? raw : null);
  }

  void _persist(String reason) {
    _setting.put(_storageKey, data.encode());
    _loggedHits.clear();
    revision.value++;
    logger.d('UidHideStore: $reason');
  }

  UidHideRule? ruleFor(UidHideScene scene, Object? uid) {
    final rule = data.match(scene: scene, uid: uid);
    if (rule != null) {
      final key = '${scene.name}:${UidHideRule.normalizeUid(uid)}';
      if (_loggedHits.add(key)) {
        logger.d(
          'UidHide hit: ${rule.displayValue} scene=${scene.name} '
          'action=${rule.action.name}',
        );
      }
    }
    return rule;
  }

  UidHideAction? actionFor(UidHideScene scene, Object? uid) =>
      ruleFor(scene, uid)?.action;

  bool isHidden(UidHideScene scene, Object? uid) =>
      actionFor(scene, uid) == UidHideAction.hide;

  /// 从内容页「隐藏此人」调用：UID 等于，三场景默认隐藏。
  bool addUid(Object? uid, {UidHideAction action = UidHideAction.hide}) {
    final value = UidHideRule.normalizeUid(uid);
    if (value.isEmpty) return false;
    return addTarget(
      value: value,
      matchType: UidHideMatchType.equals,
      action: action,
    );
  }

  bool addTarget({
    required String value,
    required UidHideMatchType matchType,
    UidHideAction action = UidHideAction.hide,
  }) {
    final changed = data.addTarget(
      value: value,
      matchType: matchType,
      action: action,
    );
    if (changed) {
      _persist('add $matchType $value action=${action.name}');
    }
    return changed;
  }

  void setDisabled(bool value) {
    if (data.disabled == value) return;
    data.disabled = value;
    _persist('disabled=$value');
  }

  void setRuleEnabled(UidHideRule rule, bool enabled) {
    if (rule.enabled == enabled) return;
    rule.enabled = enabled;
    _persist('${rule.key} enabled=$enabled');
  }

  void setRuleAction(UidHideRule rule, UidHideAction action) {
    if (rule.action == action) return;
    rule.action = action;
    _persist('${rule.key} action=${action.name}');
  }

  void removeRule(UidHideRule rule) {
    if (data.removeRule(rule)) {
      _persist('remove ${rule.key}');
    }
  }

  void removeTarget(UidHideRule rule) {
    final removed = data.removeTarget(rule);
    if (removed > 0) {
      _persist('remove target ${rule.matchType.name}:${rule.value} ($removed)');
    }
  }

  /// 从 B 站黑名单导入：只补缺失的 UID 等于规则，不覆盖已有设置。
  int importUids(Iterable<int> uids) {
    var added = 0;
    for (final uid in uids) {
      if (data.addTarget(
        value: '$uid',
        matchType: UidHideMatchType.equals,
        action: UidHideAction.hide,
      )) {
        added++;
      }
    }
    if (added > 0) {
      _persist('import $added uids');
    }
    return added;
  }

  /// 会被推送到 B 站的 UID（仅 UID 等于，长度规则不是具体用户）。
  Set<int> get equalsUids => data.equalsUids;
}
