import 'dart:convert';

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_rule.dart';
import 'package:get/get.dart' show RxInt;

abstract final class UidHideStoreKey {
  static const config = 'uidHideConfig';
}

/// 严格度：直接隐藏 > 显示占位遮罩 > 折叠
extension UidHideActionSeverity on UidHideAction {
  int get severity => switch (this) {
    UidHideAction.hide => 3,
    UidHideAction.mask => 2,
    UidHideAction.collapse => 1,
    UidHideAction.defaultAction => 0,
  };
}

/// 单例：持有全部细则规则、各分区「默认隐藏方式」与一键禁用开关
/// 落盘为 GStorage.setting 中的一段 JSON 字符串，不注册 Hive adapter、
/// 不写作者已有的任何 key
class UidHideStore {
  UidHideStore._();

  static final UidHideStore instance = UidHideStore._();

  /// 规则集变化计数，UI 用 Obx 监听以重建
  final RxInt revision = RxInt(0);

  Map<UidHideScene, List<UidHideRule>> _rules = {
    for (final scene in UidHideScene.values) scene: <UidHideRule>[],
  };
  final Map<UidHideScene, UidHideAction> _defaults = {
    for (final scene in UidHideScene.values) scene: UidHideAction.hide,
  };
  bool _disabled = false;

  bool get disabled => _disabled;

  List<UidHideRule> rulesOf(UidHideScene scene) => _rules[scene] ?? const [];

  /// 分区顶部的「默认隐藏方式」，只允许隐藏动作三档
  UidHideAction defaultActionOf(UidHideScene scene) =>
      _defaults[scene] ?? UidHideAction.hide;

  /// 隐藏方式集合中的「按照默认隐藏」在此解析为实际档位
  UidHideAction resolve(UidHideScene scene, UidHideAction action) =>
      action == UidHideAction.defaultAction ? defaultActionOf(scene) : action;

  /// 命中判定：同分区多条命中时取最严的隐藏方式集合档位
  UidHideAction? judge(UidHideScene scene, String? targetUid) {
    if (_disabled || targetUid == null || targetUid.isEmpty) {
      return null;
    }
    UidHideAction? best;
    for (final rule in rulesOf(scene)) {
      if (!rule.matches(targetUid)) {
        continue;
      }
      final action = resolve(scene, rule.action);
      if (best == null || action.severity > best.severity) {
        best = action;
      }
    }
    return best;
  }

  void load() {
    final raw = GStorage.setting.get(UidHideStoreKey.config) as String?;
    if (raw == null || raw.isEmpty) {
      return;
    }
    try {
      final json = jsonDecode(raw);
      if (json is! Map) {
        return;
      }
      _disabled = json['disabled'] == true;
      final defaults = json['defaults'];
      if (defaults is Map) {
        for (final scene in UidHideScene.values) {
          final action = UidHideAction.fromName(
            defaults[scene.name] as String?,
          );
          if (action != null && action != UidHideAction.defaultAction) {
            _defaults[scene] = action;
          }
        }
      }
      final rules = json['rules'];
      if (rules is Map) {
        final next = <UidHideScene, List<UidHideRule>>{
          for (final scene in UidHideScene.values) scene: <UidHideRule>[],
        };
        for (final scene in UidHideScene.values) {
          final list = rules[scene.name];
          if (list is List) {
            for (final item in list) {
              final rule = UidHideRule.fromJson(item);
              if (rule != null) {
                next[scene]!.add(rule);
              }
            }
          }
        }
        _rules = next;
      }
    } catch (_) {
      // 脏数据按空配置处理，保存时整体覆盖
    }
  }

  Future<void> save() async {
    final json = {
      'disabled': _disabled,
      'defaults': {
        for (final scene in UidHideScene.values)
          scene.name: defaultActionOf(scene).name,
      },
      'rules': {
        for (final scene in UidHideScene.values)
          scene.name: rulesOf(scene).map((e) => e.toJson()).toList(),
      },
    };
    await GStorage.setting.put(UidHideStoreKey.config, jsonEncode(json));
    revision.value++;
  }

  Future<void> setDisabled(bool disabled) async {
    if (_disabled == disabled) {
      return;
    }
    _disabled = disabled;
    await save();
  }

  Future<void> setDefaultAction(
    UidHideScene scene,
    UidHideAction action,
  ) async {
    if (action == UidHideAction.defaultAction) {
      return;
    }
    if (defaultActionOf(scene) == action) {
      return;
    }
    _defaults[scene] = action;
    await save();
  }

  /// 内容页「隐藏此人」与手动添加：写入三个分区，动作均为「按照默认隐藏」
  Future<bool> addUser(String rawUid) async {
    final uid = normalizeUid(rawUid);
    if (uid == null) {
      return false;
    }
    var changed = false;
    final rule = UidHideRule(
      matchType: UidHideMatchType.equals,
      uid: uid,
      length: null,
      action: UidHideAction.defaultAction,
    );
    for (final scene in UidHideScene.values) {
      changed |= _upsert(scene, rule);
    }
    if (changed) {
      await save();
    }
    return changed;
  }

  /// 手动添加细则规则（单分区）
  Future<bool> addRule(UidHideScene scene, UidHideRule rule) async {
    final changed = _upsert(scene, rule);
    if (changed) {
      await save();
    }
    return changed;
  }

  /// 同 matchType+同值幂等覆盖动作；否则追加。equals 排前。
  bool _upsert(UidHideScene scene, UidHideRule rule) {
    final list = _rules.putIfAbsent(scene, () => []);
    for (var i = 0; i < list.length; i++) {
      final old = list[i];
      if (old.matchType == rule.matchType &&
          old.uid == rule.uid &&
          old.length == rule.length) {
        if (old.action == rule.action) {
          return false;
        }
        list[i] = rule;
        return true;
      }
    }
    list
      ..add(rule)
      ..sort((a, b) {
        final t = a.typeOrder.compareTo(b.typeOrder);
        if (t != 0) {
          return t;
        }
        return b.action.severity.compareTo(a.action.severity);
      });
    return true;
  }

  Future<bool> removeRule(UidHideScene scene, UidHideRule rule) async {
    final list = _rules[scene];
    if (list == null) {
      return false;
    }
    final before = list.length;
    list.removeWhere(
      (e) =>
          e.matchType == rule.matchType &&
          e.uid == rule.uid &&
          e.length == rule.length,
    );
    if (list.length == before) {
      return false;
    }
    await save();
    return true;
  }

  /// 「删除该用户全部 tab 规则」：按 UID 删除三个分区的 equals 规则
  Future<bool> removeUser(String rawUid) async {
    final uid = normalizeUid(rawUid);
    if (uid == null) {
      return false;
    }
    var changed = false;
    for (final scene in UidHideScene.values) {
      final list = _rules[scene];
      if (list == null) {
        continue;
      }
      final before = list.length;
      list.removeWhere(
        (e) => e.matchType == UidHideMatchType.equals && e.uid == uid,
      );
      changed |= list.length != before;
    }
    if (changed) {
      await save();
    }
    return changed;
  }
}
