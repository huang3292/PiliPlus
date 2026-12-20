enum UidHideScene {
  reply('评论'),
  video('视频'),
  dynamic('动态');

  const UidHideScene(this.label);

  final String label;

  static UidHideScene? fromName(String? name) {
    for (final scene in values) {
      if (scene.name == name) {
        return scene;
      }
    }
    return null;
  }
}

enum UidHideMatchType {
  equals('UID等于'),
  length('UID长度');

  const UidHideMatchType(this.label);

  final String label;

  static UidHideMatchType? fromName(String? name) {
    for (final type in values) {
      if (type.name == name) {
        return type;
      }
    }
    return null;
  }
}

/// 隐藏方式集合：直接隐藏 / 显示占位遮罩 / 折叠 / 按照默认隐藏
/// 分区「默认隐藏方式」只能取前三档（realActions），不含 default
enum UidHideAction {
  hide('直接隐藏'),
  mask('显示占位遮罩'),
  collapse('折叠'),
  defaultAction('按照默认隐藏');

  const UidHideAction(this.label);

  final String label;

  static const List<UidHideAction> realActions = [hide, mask, collapse];

  static UidHideAction? fromName(String? name) {
    for (final action in values) {
      if (action.name == name) {
        return action;
      }
    }
    return null;
  }
}

/// 归一化 UID 字符串，非法返回 null
String? normalizeUid(String? raw) {
  if (raw == null) {
    return null;
  }
  final uid = raw.trim();
  if (uid.isEmpty || uid.length > 20) {
    return null;
  }
  for (final code in uid.codeUnits) {
    if (code < 0x30 || code > 0x39) {
      return null;
    }
  }
  return uid;
}

/// 归一化 UID 长度（十进制位数），非法返回 null
int? normalizeLength(int? length) {
  if (length == null || length < 1 || length > 20) {
    return null;
  }
  return length;
}

/// 细则规则：一条详细、确切的规则
class UidHideRule {
  const UidHideRule._({
    required this.matchType,
    required this.uid,
    required this.length,
    required this.action,
  });

  factory UidHideRule.forUid(String uid, UidHideAction action) => UidHideRule._(
    matchType: UidHideMatchType.equals,
    uid: uid,
    length: null,
    action: action,
  );

  factory UidHideRule.forLength(int length, UidHideAction action) =>
      UidHideRule._(
        matchType: UidHideMatchType.length,
        uid: null,
        length: length,
        action: action,
      );

  final UidHideMatchType matchType;

  /// matchType == equals 时有效
  final String? uid;

  /// matchType == length 时有效
  final int? length;

  final UidHideAction action;

  bool matches(String? targetUid) {
    if (targetUid == null || targetUid.isEmpty) {
      return false;
    }
    switch (matchType) {
      case UidHideMatchType.equals:
        return uid != null && uid == targetUid;
      case UidHideMatchType.length:
        return length != null && length == targetUid.length;
    }
  }

  /// equals 优先于 length
  int get typeOrder => matchType == UidHideMatchType.equals ? 0 : 1;

  Map<String, dynamic> toJson() => {
    'matchType': matchType.name,
    'uid': uid,
    'length': length,
    'action': action.name,
  };

  static UidHideRule? fromJson(dynamic json) {
    if (json is! Map) {
      return null;
    }
    final matchTypeName = json['matchType'];
    final actionName = json['action'];
    if (matchTypeName is! String || actionName is! String) {
      return null;
    }
    final matchType = UidHideMatchType.fromName(matchTypeName);
    final action = UidHideAction.fromName(actionName);
    if (matchType == null || action == null) {
      return null;
    }
    switch (matchType) {
      case UidHideMatchType.equals:
        final uid = normalizeUid(json['uid'] as String?);
        if (uid == null) {
          return null;
        }
        return UidHideRule.forUid(uid, action);
      case UidHideMatchType.length:
        final length = json['length'];
        if (length is! int) {
          return null;
        }
        final normalized = normalizeLength(length);
        if (normalized == null) {
          return null;
        }
        return UidHideRule.forLength(normalized, action);
    }
  }
}
