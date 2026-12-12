/// 隐藏判定核心：只做纯计算，不碰网络、不碰存储，也不认识 Hive 里的偏好。
/// 缺数据一律按「放行」处理，宁可漏藏也不误藏，避免把接口没给字段的条目
/// 当成条件成立。
library;

import 'package:PiliPlus/utils/filter/filter_debug.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';

class FilterSubject {
  final int? uid;
  final String? nickname;
  final int? replyId;
  final int? videoId;
  final int? dynId;
  final String? replyContent;
  final String? dynText;
  final String? dynTitle;
  final String? dynOrigText;
  final String? videoTitle;
  final String? videoZone;
  final int? level;

  /// 认证：`<0` 无、`0` 个人、`1` 机构；null 表示这个接口没给。
  final int? officialType;

  /// 会员类型：`0` 无、`1` 月度、`2` 年度及以上；null 表示没给。
  final int? vipType;

  /// `1` 表示会员仍在有效期内。
  final int? vipStatus;

  const FilterSubject({
    this.uid,
    this.nickname,
    this.replyId,
    this.videoId,
    this.dynId,
    this.replyContent,
    this.dynText,
    this.dynTitle,
    this.dynOrigText,
    this.videoTitle,
    this.videoZone,
    this.level,
    this.officialType,
    this.vipType,
    this.vipStatus,
  });

  int? get uidLength => uid?.toString().length;

  int? itemIdFor(FilterTarget target) => switch (target) {
    FilterTarget.reply => replyId,
    FilterTarget.video => videoId,
    FilterTarget.dyn => dynId,
    FilterTarget.search || FilterTarget.danmaku => null,
  };

  /// 有效大会员要看 status，过期号 type 可能还留着 1/2。
  bool? get vipEffective {
    if (vipType == null || vipStatus == null) return null;
    return vipStatus == 1 && vipType! > 0;
  }

  Object? valueOf(FilterField field) => switch (field) {
    FilterField.replyContent => _text(replyContent),
    FilterField.dynText => _text(dynText),
    FilterField.dynTitle => _text(dynTitle),
    FilterField.dynOrigText => _text(dynOrigText),
    FilterField.videoTitle => _text(videoTitle),
    FilterField.videoZone => _text(videoZone),
    FilterField.nickname => _text(nickname),
    FilterField.uid => uid != null && uid! > 0 ? uid : null,
    FilterField.uidPattern => _text(
      uid != null && uid! > 0 ? uid.toString() : null,
    ),
    FilterField.uidSet => uid != null && uid! > 0 ? uid : null,
    FilterField.uidLength => uidLength,
    FilterField.itemId => null,
    FilterField.level => level,
    FilterField.official => _normalizedOfficial,
    FilterField.vipType => vipType,
    FilterField.vipEffective => vipEffective,
  };

  /// 空字符串跟「接口没给这个字段」按同一件事处理：反向条件（不包含、
  /// 不等于）不能因为内容为空就判定成立。
  static String? _text(String? value) =>
      value == null || value.isEmpty ? null : value;

  int? get _normalizedOfficial {
    final value = officialType;
    if (value == null) return null;
    return value < 0 ? -1 : value;
  }
}

class FilterDecision {
  /// 为空表示放行。
  final FilterAction? action;
  final FilterRule? rule;
  final FilterSource? source;

  /// 给人看的说明，用来回答「这条为什么被藏了」。
  final String reason;

  /// 命中的那一段原文（关键字、UID 或正则匹配到的子串），遮罩上标注用。
  final String? snippet;

  const FilterDecision._({
    this.action,
    this.rule,
    this.source,
    this.reason = '',
    this.snippet,
  });

  const FilterDecision.pass() : this._();

  factory FilterDecision.hidden({
    required FilterAction action,
    FilterRule? rule,
    required FilterSource source,
    required String reason,
    String? snippet,
  }) => FilterDecision._(
    action: action,
    rule: rule,
    source: source,
    reason: reason,
    snippet: snippet,
  );

  bool get isHidden => action != null;

  bool get shouldRemove => action == FilterAction.remove;
}

class FilterEngine {
  final FilterConfig _config;
  final Map<String, RegExp?> _compiled = {};

  FilterEngine(this._config);

  /// 没有任何隐藏来源时调用方可以完全跳过判定。
  bool get hasActiveRules => _config.hasActiveRules;

  RegExp? _regExpFor(String source, bool caseSensitive) {
    final key = caseSensitive ? 'C$source' : 'i$source';
    if (_compiled.containsKey(key)) return _compiled[key];
    RegExp? built;
    try {
      built = RegExp(source, caseSensitive: caseSensitive);
    } on FormatException {
      built = null;
    }
    return _compiled[key] = built;
  }

  /// 优先级：手动例外 → 明确隐藏 → B 站黑名单 → 手动规则 → 迁移来的旧关键词。
  FilterDecision decide({
    required FilterTarget target,
    required FilterSubject subject,
    bool blacklisted = false,
    bool useOfficialBlacklist = true,
    int? accountMid,
    VideoContext videoContext = VideoContext.other,
    DynamicContext dynamicContext = DynamicContext.main,
  }) {
    for (final exempt in _config.exempts) {
      if (exempt.uid == subject.uid &&
          subject.uid != null &&
          exempt.matchesAccount(accountMid)) {
        return const FilterDecision.pass();
      }
    }

    final explicit = _firstHit(
      target,
      subject,
      explicitOnly: true,
      accountMid: accountMid,
      videoContext: videoContext,
      dynamicContext: dynamicContext,
    );
    if (explicit != null) return explicit;

    final official =
        _config.blacklistTargets.contains(target) &&
        (blacklisted ||
            (useOfficialBlacklist &&
                subject.uid != null &&
                _config.officialBlacklist.any(
                  (entry) => entry.uid == subject.uid,
                )));
    if (official) {
      return FilterDecision.hidden(
        action: _config.actionFor(target),
        source: FilterSource.official,
        reason: blacklisted && !useOfficialBlacklist
            ? '在应用本地黑名单里'
            : '在 B 站黑名单里',
        snippet: subject.uid?.toString(),
      );
    }

    final general = _firstHit(
      target,
      subject,
      explicitOnly: false,
      legacyOnly: false,
      accountMid: accountMid,
      videoContext: videoContext,
      dynamicContext: dynamicContext,
    );
    if (general != null) return general;

    final legacy = _firstHit(
      target,
      subject,
      explicitOnly: false,
      legacyOnly: true,
      accountMid: accountMid,
      videoContext: videoContext,
      dynamicContext: dynamicContext,
    );
    if (legacy != null) return legacy;
    return const FilterDecision.pass();
  }

  /// 转发动态同时评估转发者和原作者；例外只豁免对应 UID。
  FilterDecision decideAny({
    required FilterTarget target,
    required Iterable<FilterSubject> subjects,
    bool Function(FilterSubject subject)? isBlacklisted,
    bool useOfficialBlacklist = true,
    int? accountMid,
    VideoContext videoContext = VideoContext.other,
    DynamicContext dynamicContext = DynamicContext.main,
  }) {
    int priority(FilterSource source) => switch (source) {
      FilterSource.local => 0,
      FilterSource.official => 1,
      FilterSource.manual => 2,
      FilterSource.legacy => 3,
    };

    FilterDebug.recordJudged();

    FilterDecision? best;
    for (final subject in subjects) {
      final decision = decide(
        target: target,
        subject: subject,
        blacklisted: isBlacklisted?.call(subject) ?? false,
        useOfficialBlacklist: useOfficialBlacklist,
        accountMid: accountMid,
        videoContext: videoContext,
        dynamicContext: dynamicContext,
      );
      if (!decision.isHidden) continue;
      if (best == null) {
        best = decision;
        continue;
      }
      final decisionPriority = priority(decision.source!);
      final bestPriority = priority(best.source!);
      final decisionRule = decision.rule?.priority ?? 0;
      final bestRule = best.rule?.priority ?? 0;
      if (decisionPriority < bestPriority ||
          (decisionPriority == bestPriority && decisionRule > bestRule) ||
          (decisionPriority == bestPriority &&
              decisionRule == bestRule &&
              decision.action!.strictness > best.action!.strictness)) {
        best = decision;
      }
    }
    if (best != null) {
      final first = subjects.isEmpty ? null : subjects.first;
      FilterDebug.recordHidden(
        FilterDebugHit(
          target: target.name,
          title: first?.nickname ?? '${first?.uid ?? '-'}',
          action: best.action!.label,
          reason: best.reason,
          source: best.source,
          snippet: best.snippet,
        ),
      );
    }
    return best ?? const FilterDecision.pass();
  }

  FilterDecision? _firstHit(
    FilterTarget target,
    FilterSubject subject, {
    required bool explicitOnly,
    bool legacyOnly = false,
    required int? accountMid,
    required VideoContext videoContext,
    required DynamicContext dynamicContext,
  }) {
    FilterDecision? best;
    for (final rule in _config.rules) {
      if (!rule.enabled || !rule.targets.contains(target)) continue;
      if (rule.source.isExplicit != explicitOnly) continue;
      if ((rule.source == FilterSource.legacy) != legacyOnly) continue;
      if (!_ruleHits(
        rule,
        subject,
        target,
        videoContext: videoContext,
        dynamicContext: dynamicContext,
      )) {
        if (FilterDebug.enabled) {
          _recordMissingIfAny(
            rule,
            subject,
            target,
            videoContext: videoContext,
            dynamicContext: dynamicContext,
          );
        }
        continue;
      }
      final decision = FilterDecision.hidden(
        action: rule.action ?? _config.actionFor(target),
        rule: rule,
        source: rule.source,
        reason: rule.source == FilterSource.legacy
            ? '旧关键词：${rule.summary}'
            : rule.summary,
        snippet: _snippetFor(rule, subject, target),
      );
      if (best == null ||
          rule.priority > (best.rule?.priority ?? 0) ||
          (rule.priority == (best.rule?.priority ?? 0) &&
              decision.action!.strictness > best.action!.strictness)) {
        best = decision;
      }
    }
    return best;
  }

  /// 规则没命中时判断「是不是因为字段取不到」，供诊断统计使用。
  void _recordMissingIfAny(
    FilterRule rule,
    FilterSubject subject,
    FilterTarget target, {
    required VideoContext videoContext,
    required DynamicContext dynamicContext,
  }) {
    if (target == FilterTarget.video &&
        rule.videoContexts != null &&
        !rule.videoContexts!.contains(videoContext)) {
      return;
    }
    if (target == FilterTarget.dyn &&
        rule.dynamicContexts != null &&
        !rule.dynamicContexts!.contains(dynamicContext)) {
      return;
    }
    FilterField? blocked;
    for (final condition in rule.conditions) {
      if (!_hasValue(condition, subject, target)) {
        blocked = condition.field;
        continue;
      }
      if (!_conditionHits(condition, subject, target)) return;
    }
    if (blocked == null) return;
    FilterDebug.recordMissing(
      blocked,
      FilterDebugHit(
        target: target.name,
        title: subject.nickname ?? '${subject.uid ?? '-'}',
        action: '未隐藏',
        reason: '规则 ${rule.summary} 因为缺少「${blocked.label}」没能判定',
      ),
    );
  }

  bool _hasValue(
    FilterCondition condition,
    FilterSubject subject,
    FilterTarget target,
  ) {
    final field = condition.field;
    if (field == FilterField.uid ||
        field == FilterField.uidPattern ||
        field == FilterField.uidSet ||
        field == FilterField.uidLength) {
      return subject.uid != null && subject.uid! > 0;
    }
    if (field == FilterField.itemId) {
      final id = subject.itemIdFor(target);
      return id != null && id > 0;
    }
    if (field == FilterField.vipType ||
        field == FilterField.official ||
        field == FilterField.level) {
      return subject.valueOf(field) != null;
    }
    if (field == FilterField.vipEffective) {
      return subject.vipType != null && subject.vipStatus != null;
    }
    return subject.valueOf(field) != null;
  }

  /// 命中的那一段原文，遮罩上标出来给用户看。
  String? _snippetFor(
    FilterRule rule,
    FilterSubject subject,
    FilterTarget target,
  ) {
    for (final condition in rule.conditions) {
      final field = condition.field;
      if (field == FilterField.uid ||
          field == FilterField.uidPattern ||
          field == FilterField.uidSet ||
          field == FilterField.uidLength) {
        if (subject.uid != null) return '${subject.uid}';
        continue;
      }
      if (field == FilterField.itemId) {
        final id = subject.itemIdFor(target);
        if (id != null) return '$id';
        continue;
      }
      if (field.kind != FilterFieldKind.text) continue;
      final value = subject.valueOf(field);
      if (value is! String || value.isEmpty) continue;
      final needle = condition.values.isEmpty ? null : condition.values.first;
      if (needle == null || needle.isEmpty) continue;
      if (condition.op == FilterOp.matches ||
          condition.op == FilterOp.notMatches) {
        final regExp = _regExpFor(needle, condition.caseSensitive);
        final match = regExp?.firstMatch(value);
        final group = match?.group(0);
        if (group != null && group.isNotEmpty) return group;
        continue;
      }
      final haystack = _fold(value, condition.caseSensitive);
      final index = haystack.indexOf(_fold(needle, condition.caseSensitive));
      if (index < 0) continue;
      final end = index + needle.length;
      return value.substring(index, end > value.length ? value.length : end);
    }
    return null;
  }

  /// 一条规则里的条件是「且」关系。
  bool _ruleHits(
    FilterRule rule,
    FilterSubject subject,
    FilterTarget target, {
    required VideoContext videoContext,
    required DynamicContext dynamicContext,
  }) {
    if (target == FilterTarget.video &&
        rule.videoContexts != null &&
        !rule.videoContexts!.contains(videoContext)) {
      return false;
    }
    if (target == FilterTarget.dyn &&
        rule.dynamicContexts != null &&
        !rule.dynamicContexts!.contains(dynamicContext)) {
      return false;
    }
    for (final condition in rule.conditions) {
      if (!_conditionHits(condition, subject, target)) return false;
    }
    return rule.conditions.isNotEmpty;
  }

  bool _conditionHits(
    FilterCondition condition,
    FilterSubject subject,
    FilterTarget target,
  ) {
    if (condition.field == FilterField.uidLength) {
      final uid = subject.uid;
      return uid != null && uid > 0 && _hitsUidLength(condition, uid);
    }
    if (condition.field == FilterField.itemId) {
      final id = subject.itemIdFor(target);
      return id != null && id > 0 && _hitsNumber(condition, id);
    }
    if (condition.field == FilterField.uidSet) {
      final uid = subject.uid;
      if (uid == null || uid <= 0) return false;
      return switch (condition.op) {
        FilterOp.inList => condition.values.any(
          (value) => int.tryParse(value) == uid,
        ),
        FilterOp.notInList => !condition.values.any(
          (value) => int.tryParse(value) == uid,
        ),
        _ => false,
      };
    }
    if (condition.field == FilterField.dynText && condition.matchOrig) {
      final text = subject.valueOf(condition.field) as String?;
      final rawOrig = subject.dynOrigText;
      final orig = rawOrig == null || rawOrig.isEmpty ? null : rawOrig;
      if (text == null && orig == null) return false;
      final negative =
          condition.op == FilterOp.notContains ||
          condition.op == FilterOp.notEquals ||
          condition.op == FilterOp.notMatches;
      if (negative) {
        return (text == null || _hitsText(condition, text)) &&
            (orig == null || _hitsText(condition, orig));
      }
      return (text != null && _hitsText(condition, text)) ||
          (orig != null && _hitsText(condition, orig));
    }
    final value = subject.valueOf(condition.field);
    if (value == null) return false;
    return switch (condition.field.kind) {
      FilterFieldKind.text => _hitsText(condition, value as String),
      FilterFieldKind.number => _hitsNumber(condition, value as int),
      FilterFieldKind.choice => _hitsCode(condition, (value as int).toString()),
      FilterFieldKind.toggle => _codeEquals(
        condition,
        (value as bool) ? '1' : '0',
      ),
      FilterFieldKind.list => false,
    };
  }

  bool _hitsText(FilterCondition condition, String text) {
    if (condition.op == FilterOp.matches ||
        condition.op == FilterOp.notMatches) {
      final regExp = _regExpFor(
        condition.values.first,
        condition.caseSensitive,
      );
      if (regExp == null) return false;
      final matched = regExp.hasMatch(text);
      return condition.op == FilterOp.matches ? matched : !matched;
    }

    final needle = _fold(condition.values.first, condition.caseSensitive);
    final haystack = _fold(text, condition.caseSensitive);
    return switch (condition.op) {
      FilterOp.contains => haystack.contains(needle),
      FilterOp.notContains => !haystack.contains(needle),
      FilterOp.equals => haystack == needle,
      FilterOp.notEquals => haystack != needle,
      FilterOp.startsWith => haystack.startsWith(needle),
      FilterOp.endsWith => haystack.endsWith(needle),
      _ => false,
    };
  }

  bool _hitsUidLength(FilterCondition condition, int uid) {
    int minFor(int length) {
      var value = 1;
      for (var i = 1; i < length; i++) {
        value *= 10;
      }
      return value;
    }

    int maxFor(int length) {
      if (length >= 19) return 0x7fffffffffffffff;
      var value = 9;
      for (var i = 1; i < length; i++) {
        value = value * 10 + 9;
      }
      return value;
    }

    if (condition.op == FilterOp.between) {
      final minLength = int.tryParse(condition.values[0]);
      final maxLength = int.tryParse(condition.values[1]);
      if (minLength == null || maxLength == null) return false;
      return uid >= minFor(minLength) && uid <= maxFor(maxLength);
    }
    final length = int.tryParse(condition.values.first);
    if (length == null) return false;
    final min = minFor(length);
    final max = maxFor(length);
    return switch (condition.op) {
      FilterOp.equals => uid >= min && uid <= max,
      FilterOp.notEquals => uid < min || uid > max,
      FilterOp.lt => uid < min,
      FilterOp.lte => uid <= max,
      FilterOp.gt => uid > max,
      FilterOp.gte => uid >= min,
      _ => false,
    };
  }

  bool _hitsNumber(FilterCondition condition, int actual) {
    if (condition.op == FilterOp.between) {
      if (condition.values.length < 2) return false;
      final min = int.tryParse(condition.values[0]);
      final max = int.tryParse(condition.values[1]);
      if (min == null || max == null) return false;
      return actual >= min && actual <= max;
    }
    final bound = int.tryParse(condition.values.first);
    if (bound == null) return false;
    return switch (condition.op) {
      FilterOp.equals => actual == bound,
      FilterOp.notEquals => actual != bound,
      FilterOp.lt => actual < bound,
      FilterOp.lte => actual <= bound,
      FilterOp.gt => actual > bound,
      FilterOp.gte => actual >= bound,
      _ => false,
    };
  }

  /// 认证/会员类型这类固定选项，存的是接口口径的编号。
  bool _hitsCode(FilterCondition condition, String actual) =>
      switch (condition.op) {
        FilterOp.inList => condition.values.contains(actual),
        FilterOp.notInList => !condition.values.contains(actual),
        _ => false,
      };

  bool _codeEquals(FilterCondition condition, String actual) =>
      switch (condition.op) {
        FilterOp.equals => condition.values.first == actual,
        FilterOp.notEquals => condition.values.first != actual,
        _ => false,
      };

  static String _fold(String value, bool caseSensitive) =>
      caseSensitive ? value : value.toLowerCase();

  /// 编辑页的「测试一下」：拿一段文字冒充各字段。
  FilterDecision preview({
    required FilterTarget target,
    required String sample,
    VideoContext videoContext = VideoContext.other,
    DynamicContext dynamicContext = DynamicContext.main,
  }) => decide(
    target: target,
    subject: FilterSubject(
      uid: int.tryParse(sample),
      nickname: sample,
      replyId: int.tryParse(sample),
      videoId: int.tryParse(sample),
      dynId: int.tryParse(sample),
      replyContent: sample,
      dynText: sample,
      dynOrigText: sample,
      videoTitle: sample,
      videoZone: sample,
      level: int.tryParse(sample),
    ),
    videoContext: videoContext,
    dynamicContext: dynamicContext,
  );
}
