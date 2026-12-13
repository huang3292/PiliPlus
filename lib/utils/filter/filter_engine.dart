/// 隐藏判定核心：只做纯计算，不碰网络、不碰存储，也不认识 Hive 里的偏好。
/// 缺数据一律按「放行」处理，宁可漏藏也不误藏，避免把接口没给字段的条目
/// 当成条件成立。
library;

import 'package:PiliPlus/utils/filter/filter_debug.dart';
import 'package:PiliPlus/utils/filter/filter_log.dart';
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

  /// 评论场景：当前视频的简介，供 [FilterField.replyEqualsIntro] 比对。
  final String? videoIntro;

  /// 评论场景：是否带货（正文前缀或结构化 urls 命中）。
  final bool? replyIsGoods;

  /// 动态场景：是否为带货动态（结构化 additional.type）。
  final bool? dynIsGoods;

  /// 视频场景：点赞率(%)、播放量、时长(秒)，供阈值预设规则使用。
  final int? videoLikeRatio;
  final int? videoView;
  final int? videoDuration;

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
    this.videoIntro,
    this.replyIsGoods,
    this.dynIsGoods,
    this.videoLikeRatio,
    this.videoView,
    this.videoDuration,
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
    // 「评论正文 == 视频简介」：缺任一侧都按放行（null），不误伤。
    FilterField.replyEqualsIntro => videoIntro == null || replyContent == null
        ? null
        : replyContent!.trim() == videoIntro!.trim(),
    FilterField.dynIsGoods => dynIsGoods,
    FilterField.replyIsGoods => replyIsGoods,
    FilterField.videoLikeRatio => videoLikeRatio,
    FilterField.videoView => videoView,
    FilterField.videoDuration => videoDuration,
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
  ///
  /// [silent] 只给 [decideAny] 用：多主体要合成一条日志，
  /// 每个主体再各打一遍就重复了。
  ///
  /// [traceOut] 同样是给 [decideAny] 用的：它要先把落选原因收集起来，
  /// 等汇总时再打，所以不能在自己的方法体里新建。
  FilterDecision decide({
    required FilterTarget target,
    required FilterSubject subject,
    bool blacklisted = false,
    bool useOfficialBlacklist = true,
    int? accountMid,
    VideoContext videoContext = VideoContext.other,
    DynamicContext dynamicContext = DynamicContext.main,
    bool silent = false,
    List<String>? traceOut,
  }) {
    // 只有真要打日志才建 trace：列表滚动时省掉这些字符串拼接，
    // 判定本身不因为加了日志变慢。
    final trace =
        traceOut ??
        (!silent && FilterLog.enabled && FilterLog.verbose
            ? <String>[]
            : null);

    FilterDecision emit(FilterDecision decision) {
      if (!silent && FilterLog.enabled) {
        _logDecision(
          target: target,
          subject: subject,
          decision: decision,
          trace: trace,
          videoContext: videoContext,
          dynamicContext: dynamicContext,
        );
      }
      return decision;
    }

    for (final exempt in _config.exempts) {
      if (exempt.uid == subject.uid &&
          subject.uid != null &&
          exempt.matchesAccount(accountMid)) {
        trace?.add('uid=${exempt.uid} 在豁免（白名单）里，直接放行');
        return emit(const FilterDecision.pass());
      }
    }

    final explicit = _firstHit(
      target,
      subject,
      explicitOnly: true,
      accountMid: accountMid,
      videoContext: videoContext,
      dynamicContext: dynamicContext,
      trace: trace,
    );
    if (explicit != null) return emit(explicit);

    final localHit = blacklisted && _config.localHits(target);
    final officialHit =
        useOfficialBlacklist &&
        _config.officialHits(target) &&
        subject.uid != null &&
        _config.officialBlacklist.any((entry) => entry.uid == subject.uid);
    if (localHit || officialHit) {
      trace?.add(
        'uid 在${localHit ? '应用本地黑名单' : ''}'
        '${localHit && officialHit ? ' + ' : ''}'
        '${officialHit ? 'B 站黑名单' : ''}里，且该范围勾了跟随黑名单',
      );
      return emit(
        FilterDecision.hidden(
          action: _config.actionFor(target),
          // 只有 B 站名单命中才写 official，只有本地名单命中写 localBlacklist，
          // 两个都命中按 official（本地是子集，说 B 站更准确）。
          source: officialHit
              ? FilterSource.official
              : FilterSource.localBlacklist,
          reason: localHit && officialHit
              ? '在应用本地黑名单与 B 站黑名单里'
              : localHit
              ? '在应用本地黑名单里'
              : '在 B 站黑名单里',
          snippet: subject.uid?.toString(),
        ),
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
      trace: trace,
    );
    if (general != null) return emit(general);

    final legacy = _firstHit(
      target,
      subject,
      explicitOnly: false,
      legacyOnly: true,
      accountMid: accountMid,
      videoContext: videoContext,
      dynamicContext: dynamicContext,
      trace: trace,
    );
    if (legacy != null) return emit(legacy);
    if (trace != null && trace.isEmpty) {
      final applicable = _config.allRules
          .where((rule) => rule.enabled && rule.targets.contains(target))
          .length;
      trace.add('该范围启用的规则有 $applicable 条，没有一条命中');
    }
    return emit(const FilterDecision.pass());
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
      // 本地黑名单和 B 站黑名单是同一档：都是「名单」，不该互相压过，
      // 谁先命中就按谁；区分它们只为了日志和遮罩提示说人话。
      FilterSource.localBlacklist || FilterSource.official => 1,
      FilterSource.manual => 2,
      // 内置预设和旧关键词迁移同档：都是升级带过来的统一隐藏规则。
      FilterSource.legacy || FilterSource.preset => 3,
    };

    FilterDebug.recordJudged();

    final list = subjects.toList(growable: false);
    final decisions = <FilterDecision>[];
    // 每个主体一份落选原因，最后按主体拼进同一条日志。
    final traces = FilterLog.enabled && FilterLog.verbose
        ? List.generate(list.length, (_) => <String>[])
        : const <List<String>>[];
    FilterDecision? best;
    for (var index = 0; index < list.length; index++) {
      final subject = list[index];
      final decision = decide(
        target: target,
        subject: subject,
        blacklisted: isBlacklisted?.call(subject) ?? false,
        useOfficialBlacklist: useOfficialBlacklist,
        accountMid: accountMid,
        videoContext: videoContext,
        dynamicContext: dynamicContext,
        // 多主体要合成一条日志，单个主体的日志也由本方法的汇总统一打，
        // 否则同一张卡会出两行一模一样的判定。
        silent: true,
        traceOut: index < traces.length ? traces[index] : null,
      );
      decisions.add(decision);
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
      final first = list.isEmpty ? null : list.first;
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
    if (FilterLog.enabled) {
      _logAny(
        target: target,
        subjects: list,
        decisions: decisions,
        traces: traces,
        best: best,
        videoContext: videoContext,
        dynamicContext: dynamicContext,
      );
    }
    return best ?? const FilterDecision.pass();
  }

  /// 判定日志：一条一行，标题截断，带规则号、来源和片段。
  ///
  /// 格式固定成 `范围/场景 · 主体 → 结论 ｜ 依据`，方便在控制台按
  /// `🛡 判定` 过滤后从上往下扫。
  void _logDecision({
    required FilterTarget target,
    required FilterSubject subject,
    required FilterDecision decision,
    required List<String>? trace,
    required VideoContext videoContext,
    required DynamicContext dynamicContext,
  }) {
    final buffer = StringBuffer()
      ..write('${target.label}/')
      ..write(_contextLabel(target, videoContext, dynamicContext))
      ..write(' · ')
      ..write(_describe(subject, target))
      ..write(' → ')
      ..write(_verdict(decision));
    if (decision.isHidden) {
      buffer.write(' ｜来源 ${decision.source?.label ?? '未知'}');
      if (decision.snippet != null) {
        buffer.write(' ｜片段「${FilterLog.clip(decision.snippet, 24)}」');
      }
    }
    if (trace != null && trace.isNotEmpty) {
      buffer.write(' ｜${trace.join('；')}');
    }
    FilterLog.judge(buffer.toString());
  }

  /// 转发动态会把转发者和原作者一起判，这种情况合成一行，
  /// 让人一眼看出是「谁」触发的。
  void _logAny({
    required FilterTarget target,
    required List<FilterSubject> subjects,
    required List<FilterDecision> decisions,
    required List<List<String>> traces,
    required FilterDecision? best,
    required VideoContext videoContext,
    required DynamicContext dynamicContext,
  }) {
    if (subjects.length == 1) {
      _logDecision(
        target: target,
        subject: subjects.first,
        decision: best ?? const FilterDecision.pass(),
        trace: traces.isEmpty ? null : traces.first,
        videoContext: videoContext,
        dynamicContext: dynamicContext,
      );
      return;
    }
    final buffer = StringBuffer()
      ..write('${target.label}/')
      ..write(_contextLabel(target, videoContext, dynamicContext))
      ..write(' · ${subjects.length} 个主体');
    for (var i = 0; i < subjects.length; i++) {
      final decision = i < decisions.length
          ? decisions[i]
          : const FilterDecision.pass();
      buffer
        ..write(' ；')
        ..write(_describe(subjects[i], target))
        ..write(' → ')
        ..write(_verdict(decision));
      if (i < traces.length && traces[i].isNotEmpty) {
        buffer.write('（${traces[i].join('；')}）');
      }
    }
    buffer.write(' ⇒ 最终 ${best == null ? '放行' : _verdict(best)}');
    FilterLog.judge(buffer.toString());
  }

  String _verdict(FilterDecision decision) {
    if (!decision.isHidden) return '放行';
    final rule = decision.rule;
    return '${decision.action!.label}'
        '${rule == null ? '' : ' 规则#${rule.id}'}'
        '（${decision.reason}）';
  }

  String _contextLabel(
    FilterTarget target,
    VideoContext videoContext,
    DynamicContext dynamicContext,
  ) => switch (target) {
    FilterTarget.video || FilterTarget.search => videoContext.label,
    FilterTarget.dyn => dynamicContext.label,
    _ => '全局',
  };

  /// 一行里放得下的主体摘要：只有判定真的要用到的字段才写，
  /// 免得日志被无关信息撑长。
  String _describe(FilterSubject subject, FilterTarget target) {
    final parts = <String>['uid=${subject.uid ?? '-'}'];
    if (subject.nickname != null) {
      parts.add('nick=${FilterLog.clip(subject.nickname, 16)}');
    }
    final id = subject.itemIdFor(target);
    if (id != null && id > 0) parts.add('id=$id');
    final text = switch (target) {
      FilterTarget.video || FilterTarget.search => subject.videoTitle,
      FilterTarget.reply => subject.replyContent,
      FilterTarget.dyn => subject.dynTitle ?? subject.dynText,
      FilterTarget.danmaku => null,
    };
    if (text != null) parts.add('「${FilterLog.clip(text, 36)}」');
    if (subject.level != null) parts.add('lv=${subject.level}');
    if (subject.vipType != null || subject.vipStatus != null) {
      parts.add('vip=${subject.vipType ?? '-'}/${subject.vipStatus ?? '-'}');
    }
    return parts.join(' ');
  }

  FilterDecision? _firstHit(
    FilterTarget target,
    FilterSubject subject, {
    required bool explicitOnly,
    bool legacyOnly = false,
    required int? accountMid,
    required VideoContext videoContext,
    required DynamicContext dynamicContext,
    List<String>? trace,
  }) {
    FilterDecision? best;
    for (final rule in _config.allRules) {
      if (!rule.enabled || !rule.targets.contains(target)) continue;
      if (rule.source.isExplicit != explicitOnly) continue;
      // preset 和 legacy 都是升级带来的统一隐藏规则，同一档处理。
      if ((rule.source == FilterSource.legacy ||
              rule.source == FilterSource.preset) !=
          legacyOnly) {
        continue;
      }
      if (!_ruleHits(
        rule,
        subject,
        target,
        videoContext: videoContext,
        dynamicContext: dynamicContext,
      )) {
        if (FilterDebug.enabled || trace != null) {
          _recordMiss(
            rule,
            subject,
            target,
            videoContext: videoContext,
            dynamicContext: dynamicContext,
            trace: trace,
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

  /// 规则没命中时给出原因：场景不符、缺字段，还是条件本身不成立。
  ///
  /// 一次计算同时服务两处：[trace] 进控制台日志，[FilterDebug] 进诊断页统计。
  /// 只在真要用的时候被调用，静止时不产生任何开销。
  void _recordMiss(
    FilterRule rule,
    FilterSubject subject,
    FilterTarget target, {
    required VideoContext videoContext,
    required DynamicContext dynamicContext,
    List<String>? trace,
  }) {
    if (target == FilterTarget.video &&
        rule.videoContexts != null &&
        !rule.videoContexts!.contains(videoContext)) {
      trace?.add(
        '规则#${rule.id} 只在 '
        '${rule.videoContexts!.map((e) => e.label).join('/')} 生效，'
        '当前是 ${videoContext.label}',
      );
      return;
    }
    if (target == FilterTarget.dyn &&
        rule.dynamicContexts != null &&
        !rule.dynamicContexts!.contains(dynamicContext)) {
      trace?.add(
        '规则#${rule.id} 只在 '
        '${rule.dynamicContexts!.map((e) => e.label).join('/')} 生效，'
        '当前是 ${dynamicContext.label}',
      );
      return;
    }
    FilterField? blocked;
    for (final condition in rule.conditions) {
      if (!_hasValue(condition, subject, target)) {
        blocked = condition.field;
        continue;
      }
      if (!_conditionHits(condition, subject, target)) {
        trace?.add(
          '规则#${rule.id}「${condition.field.label}'
          '${condition.op.label}'
          '${FilterLog.clip(condition.values.join('/'), 20)}」不成立',
        );
        return;
      }
    }
    if (blocked == null) return;
    trace?.add('规则#${rule.id} 缺「${blocked.label}」，按放行处理');
    if (!FilterDebug.enabled) return;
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
      if (index < 0 || index >= value.length) continue;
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
    // 位数换算成 UID 数值区间。Dart 的 int 是 64 位补码，10^19 已经溢出成负数，
    // 以前用户手滑填「20 位」会让 `uid >= 负数` 恒成立，一条笔误把整页清空。
    // 这里改成饱和到 int 上限，位数超出可能范围时自然判不中。
    const maxInt = 0x7fffffffffffffff;

    int minFor(int length) {
      if (length <= 0) return 1;
      var value = 1;
      for (var i = 1; i < length; i++) {
        if (value > maxInt ~/ 10) return maxInt;
        value *= 10;
      }
      return value;
    }

    int maxFor(int length) {
      if (length <= 0) return 0;
      var value = 9;
      for (var i = 1; i < length; i++) {
        if (value > (maxInt - 9) ~/ 10) return maxInt;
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
