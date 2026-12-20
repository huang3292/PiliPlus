import 'dart:convert';

/// 本地隐藏——阶段 A 只按 UID 判定。
enum UidHideScene {
  reply('评论'),
  video('视频'),
  dynamic('动态');

  const UidHideScene(this.label);

  final String label;
}

enum UidHideMatchType {
  /// UID 完全相等
  equals('UID 等于'),

  /// UID 十进制位数（如 16 位）
  length('UID 长度');

  const UidHideMatchType(this.label);

  final String label;
}

enum UidHideAction {
  /// 从列表移除，不占位置
  hide('直接隐藏'),

  /// 整条内容显示占位遮罩，点击可显示
  mask('显示占位遮罩'),

  /// 折叠为一行/一个占位块，点击展开
  collapse('折叠');

  const UidHideAction(this.label);

  final String label;
}

class UidHideRule {
  UidHideRule({
    required this.matchType,
    required this.value,
    required this.scene,
    this.action = UidHideAction.hide,
    this.enabled = true,
  });

  final UidHideMatchType matchType;

  /// equals 存规范化后的 UID；length 存十进制位数
  final String value;

  final UidHideScene scene;

  UidHideAction action;
  bool enabled;

  String get key => '${matchType.name}:$value:${scene.name}';

  String get displayValue => switch (matchType) {
    UidHideMatchType.equals => 'UID $value',
    UidHideMatchType.length => 'UID 长度 $value 位',
  };

  Map<String, dynamic> toJson() => {
    'matchType': matchType.name,
    'value': value,
    'scene': scene.name,
    'action': action.name,
    'enabled': enabled,
  };

  static UidHideRule? tryFromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final matchType = UidHideMatchType.values
        .where((e) => e.name == json['matchType'])
        .firstOrNull;
    final scene = UidHideScene.values
        .where((e) => e.name == json['scene'])
        .firstOrNull;
    final value = json['value']?.toString() ?? '';
    if (matchType == null || scene == null || value.isEmpty) {
      return null;
    }
    final action = UidHideAction.values
        .where((e) => e.name == json['action'])
        .firstOrNull;
    return UidHideRule(
      matchType: matchType,
      value: value,
      scene: scene,
      action: action ?? UidHideAction.hide,
      enabled: json['enabled'] != false,
    );
  }

  /// 规整 UID：只保留纯数字并去掉前导 0；非法返回空串
  static String normalizeUid(Object? uid) {
    if (uid == null) return '';
    final raw = uid.toString().trim();
    if (raw.isEmpty || !RegExp(r'^\d+$').hasMatch(raw)) return '';
    final digits = raw.replaceFirst(RegExp(r'^0+'), '');
    return digits.isEmpty || digits == '0' ? '' : digits;
  }

  /// 长度只接受 1~20 的整数
  static String normalizeLength(String raw) {
    final value = int.tryParse(raw.trim());
    if (value == null || value < 1 || value > 20) return '';
    return '$value';
  }
}

class UidHideRuleSet {
  UidHideRuleSet({List<UidHideRule>? rules, this.disabled = false})
    : rules = rules ?? [];

  final List<UidHideRule> rules;
  bool disabled;

  /// 先判 UID 等于，再判 UID 长度；未命中返回 null。
  UidHideRule? match({required UidHideScene scene, Object? uid}) {
    if (disabled) {
      return null;
    }
    final norm = UidHideRule.normalizeUid(uid);
    if (norm.isEmpty) {
      return null;
    }
    UidHideRule? lengthRule;
    for (final rule in rules) {
      if (!rule.enabled || rule.scene != scene) {
        continue;
      }
      switch (rule.matchType) {
        case UidHideMatchType.equals:
          if (rule.value == norm) {
            return rule;
          }
        case UidHideMatchType.length:
          if (lengthRule == null && rule.value == '${norm.length}') {
            lengthRule = rule;
          }
      }
    }
    return lengthRule;
  }

  /// 为三个场景同步添加同一目标；已存在的场景保持用户原有设置（幂等）。
  bool addTarget({
    required String value,
    required UidHideMatchType matchType,
    UidHideAction action = UidHideAction.hide,
  }) {
    final normalized = switch (matchType) {
      UidHideMatchType.equals => UidHideRule.normalizeUid(value),
      UidHideMatchType.length => UidHideRule.normalizeLength(value),
    };
    if (normalized.isEmpty) {
      return false;
    }
    var changed = false;
    for (final scene in UidHideScene.values) {
      if (rules.any(
        (rule) =>
            rule.matchType == matchType &&
            rule.value == normalized &&
            rule.scene == scene,
      )) {
        continue;
      }
      rules.add(
        UidHideRule(
          value: normalized,
          matchType: matchType,
          scene: scene,
          action: action,
        ),
      );
      changed = true;
    }
    return changed;
  }

  /// 仅删除某场景的一条规则
  bool removeRule(UidHideRule rule) => rules.remove(rule);

  /// 删除同一目标在三个场景的全部规则
  int removeTarget(UidHideRule rule) {
    final before = rules.length;
    rules.removeWhere(
      (e) => e.matchType == rule.matchType && e.value == rule.value,
    );
    return before - rules.length;
  }

  List<UidHideRule> rulesFor(UidHideScene scene) =>
      rules.where((e) => e.scene == scene).toList();

  bool hasTarget(UidHideMatchType matchType, String value) =>
      rules.any((e) => e.matchType == matchType && e.value == value);

  /// 用于同步到 B 站黑名单的 UID 集合。
  ///
  /// 只取启用的「UID 等于」规则；全局禁用或单条关闭的规则不同步。
  Set<int> get equalsUids => disabled
      ? const <int>{}
      : {
          for (final rule in rules)
            if (rule.enabled && rule.matchType == UidHideMatchType.equals)
              ?int.tryParse(rule.value),
        };

  String encode() => jsonEncode({
    'disabled': disabled,
    'rules': rules.map((e) => e.toJson()).toList(),
  });

  static UidHideRuleSet decode(String? source) {
    if (source == null || source.isEmpty) return UidHideRuleSet();
    try {
      final json = jsonDecode(source);
      if (json is! Map) return UidHideRuleSet();
      final list = json['rules'];
      final rules = <UidHideRule>[];
      if (list is List) {
        for (final item in list) {
          final rule = UidHideRule.tryFromJson(item);
          if (rule != null) rules.add(rule);
        }
      }
      return UidHideRuleSet(rules: rules, disabled: json['disabled'] == true);
    } catch (_) {
      return UidHideRuleSet();
    }
  }
}
