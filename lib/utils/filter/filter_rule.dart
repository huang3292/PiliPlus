/// 「本地隐藏」的数据模型。
///
/// 一条规则 = 生效范围 + 若干**且**关系的条件 + 命中后的动作。
/// 规则之间是「或」，命中任意一条即隐藏；[FilterExempt] 手动例外优先级最高。
///
/// 范围与字段不是随意组合的：某个列表接口拿不到的字段（例如视频卡片没有
/// 等级）不允许出现在该范围下，见 [FilterField.availableFor]。
library;

import 'dart:convert';

enum FilterTarget {
  reply('评论'),
  video('视频'),
  dyn('动态'),
  search('搜索'),
  danmaku('弹幕');

  const FilterTarget(this.label);
  final String label;

  /// 该范围在界面里能选出来的字段。
  List<FilterField> get fields =>
      FilterField.values.where((field) => field.availableFor(this)).toList();

  /// 未单独设置动作时，该范围默认怎么显示。
  FilterAction get defaultAction => this == FilterTarget.reply
      ? FilterAction.collapse
      : FilterAction.placeholder;

  static FilterTarget? parse(Object? value) => _parse(values, value);
}

/// 隐藏之后条目怎么显示。条目始终保留在列表里，只有 [remove] 才真的丢掉。
enum FilterAction {
  placeholder('占位遮罩'),
  collapse('折叠成一行'),
  remove('完全隐藏');

  const FilterAction(this.label);
  final String label;

  int get strictness => switch (this) {
    FilterAction.placeholder => 1,
    FilterAction.collapse => 2,
    FilterAction.remove => 3,
  };

  static FilterAction? parse(Object? value) => _parse(values, value);
}

enum VideoContext {
  recommend('首页推荐'),
  hot('热门相关'),
  related('相关视频'),
  favorite('收藏夹 / 播放队列'),
  search('视频搜索'),
  space('UP 主空间'),
  subscription('订阅'),
  other('其他视频列表');

  const VideoContext(this.label);

  final String label;

  static VideoContext? parse(Object? value) => _parse(values, value);
}

enum DynamicContext {
  main('主动态'),
  repost('转发列表'),
  search('搜索动态');

  const DynamicContext(this.label);

  final String label;

  static DynamicContext? parse(Object? value) => _parse(values, value);
}

/// 隐藏是谁要求的，用来说明「为什么这条被藏了」和优先级。
enum FilterSource {
  manual('手动规则'),
  local('条目里隐藏'),

  /// 应用自己的本地黑名单（`GlobalData.blackMids`）。以前这种情况会被
  /// 记成 [official]，日志于是出现「理由是本地黑名单、来源写 B 站黑名单」
  /// 的自相矛盾，遮罩提示也跟着错。
  localBlacklist('应用本地黑名单'),
  official('B 站黑名单'),
  legacy('旧关键词迁移'),

  /// 作者原有隐藏项升级成的内置预设。只可禁用、不可删除，
  /// 开关状态存独立 key，不写进 filterRules。
  preset('内置预设');

  const FilterSource(this.label);
  final String label;

  static FilterSource? parse(Object? value) => _parse(values, value);

  /// 从条目上点出来的「隐藏此人」属于明确隐藏，优先级排在 B 站黑名单之前；
  /// 手写的关键词/属性规则属于通用规则，排在黑名单之后。
  bool get isExplicit => this == FilterSource.local;
}

enum FilterFieldKind {
  /// 文本，支持包含/开头/正则等。
  text,

  /// 整数，支持比较与区间。
  number,

  /// 固定几个选项，可多选。
  choice,

  /// 是/否。
  toggle,

  /// UID 集合，界面用逐项添加，不要求手打分隔符。
  list,
}

enum FilterField {
  replyContent('评论正文', FilterFieldKind.text, {FilterTarget.reply}),
  dynText('动态正文', FilterFieldKind.text, {FilterTarget.dyn}),
  dynTitle('动态标题', FilterFieldKind.text, {FilterTarget.dyn}),
  dynOrigText('转发的原文', FilterFieldKind.text, {FilterTarget.dyn}),
  videoTitle('视频标题', FilterFieldKind.text, {FilterTarget.video}),
  videoZone('分区名称', FilterFieldKind.text, {FilterTarget.video}),
  nickname(
    '昵称',
    FilterFieldKind.text,
    {FilterTarget.reply, FilterTarget.video, FilterTarget.dyn},
  ),
  uid(
    'UID',
    FilterFieldKind.number,
    {FilterTarget.reply, FilterTarget.video, FilterTarget.dyn},
  ),
  uidPattern(
    'UID 正则',
    FilterFieldKind.text,
    {FilterTarget.reply, FilterTarget.video, FilterTarget.dyn},
  ),
  uidSet(
    'UID 集合',
    FilterFieldKind.list,
    {FilterTarget.reply, FilterTarget.video, FilterTarget.dyn},
  ),
  uidLength(
    'UID 位数',
    FilterFieldKind.number,
    {FilterTarget.reply, FilterTarget.video, FilterTarget.dyn},
  ),
  itemId(
    '条目 ID',
    FilterFieldKind.number,
    {FilterTarget.reply, FilterTarget.video, FilterTarget.dyn},
  ),
  level('用户等级', FilterFieldKind.number, {
    FilterTarget.reply,
    FilterTarget.video,
  }),
  official('认证状态', FilterFieldKind.choice, {
    FilterTarget.reply,
    FilterTarget.video,
    FilterTarget.dyn,
  }),
  vipType('大会员类型', FilterFieldKind.choice, {
    FilterTarget.reply,
    FilterTarget.video,
    FilterTarget.dyn,
  }),
  vipEffective(
    '有效大会员',
    FilterFieldKind.toggle,
    {FilterTarget.reply, FilterTarget.video, FilterTarget.dyn},
  ),

  /// 评论正文是否等于当前视频简介（作者旧设置「屏蔽复制简介评论」）。
  /// 值由调用方在评论场景带进来，用 equals/notEquals 比对。
  replyEqualsIntro(
    '与视频简介相同',
    FilterFieldKind.toggle,
    {FilterTarget.reply},
  ),

  /// 评论是否带货（作者旧设置「屏蔽带货评论」）。
  ///
  /// 旧实现看两处：正文里的带货链接前缀，以及 `content.urls` 里结构化的
  /// goodsCmControl / goodsItemId。后者在正文里可能一个字都没有，只靠文本
  /// 字段接不住，所以由调用方算好一个布尔值带进来。
  replyIsGoods('带货评论', FilterFieldKind.toggle, {FilterTarget.reply}),

  /// 动态是否带货（作者旧设置「屏蔽带货动态」，看结构化 additional.type）。
  dynIsGoods('带货动态', FilterFieldKind.toggle, {FilterTarget.dyn}),

  // 以下三个供视频阈值预设使用。加进规则引擎后，原先「不进列表」的
  // 质量过滤也能以隐藏规则的形式出现在统一界面里（动作取 remove 保持原行为）。
  videoLikeRatio('点赞率(%)', FilterFieldKind.number, {FilterTarget.video}),
  videoView('播放量', FilterFieldKind.number, {FilterTarget.video}),
  videoDuration('时长(秒)', FilterFieldKind.number, {FilterTarget.video});

  const FilterField(this.label, this.kind, this._targets);

  final String label;
  final FilterFieldKind kind;
  final Set<FilterTarget> _targets;

  bool availableFor(FilterTarget target) => _targets.contains(target);

  /// 该字段适用的范围，内置预设据此决定规则落在哪些 tab。
  Set<FilterTarget> get targets => _targets;

  /// 条目 ID 只由“仅隐藏本条”创建，普通新建规则里不展示。
  bool get userVisible => this != itemId;

  /// 该范围下为什么不能用这个字段，界面上要说清楚，不能留空入口。
  String? unavailableReason(FilterTarget target) {
    if (availableFor(target)) return null;
    return switch (this) {
      level => '${target.label}列表的接口里没有用户等级',
      official || vipType || vipEffective => '${target.label}列表的接口里没有会员与认证信息',
      _ => '${target.label}不支持「$label」',
    };
  }

  static List<(String, String)> optionsFor(FilterField field) =>
      switch (field) {
        official => const [
          ('-1', '无认证'),
          ('0', '个人认证'),
          ('1', '机构认证'),
        ],
        vipType => const [
          ('0', '无大会员'),
          ('1', '月度大会员'),
          ('2', '年度及以上大会员'),
        ],
        vipEffective => const [('1', '是'), ('0', '否')],
        _ => const [],
      };

  static String optionLabel(FilterField field, String value) {
    for (final (code, label) in optionsFor(field)) {
      if (code == value) return label;
    }
    return value;
  }

  static FilterField? parse(Object? value) => _parse(values, value);
}

enum FilterOp {
  contains('包含'),
  notContains('不包含'),
  equals('等于'),
  notEquals('不等于'),
  startsWith('开头是'),
  endsWith('结尾是'),
  matches('正则匹配'),
  notMatches('正则不匹配'),
  lt('小于'),
  lte('小于等于'),
  gt('大于'),
  gte('大于等于'),
  between('介于'),
  inList('属于'),
  notInList('不属于');

  const FilterOp(this.label);
  final String label;

  /// 该操作符需要几个值。
  int get valueCount => this == between ? 2 : 1;

  bool get needsCaseSensitive =>
      this == contains ||
      this == notContains ||
      this == equals ||
      this == notEquals ||
      this == startsWith ||
      this == endsWith ||
      this == matches ||
      this == notMatches;

  static FilterOp? parse(Object? value) => _parse(values, value);
}

T? _parse<T extends Enum>(List<T> values, Object? name) {
  if (name is! String) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

/// 界面上「怎么算命中」只列出这个字段能用的操作符。
List<FilterOp> allowedOps(FilterField field) {
  if (field == FilterField.itemId) return const [FilterOp.equals];
  return switch (field.kind) {
    FilterFieldKind.text => const [
      FilterOp.contains,
      FilterOp.notContains,
      FilterOp.equals,
      FilterOp.notEquals,
      FilterOp.startsWith,
      FilterOp.endsWith,
      FilterOp.matches,
      FilterOp.notMatches,
    ],
    FilterFieldKind.number => const [
      FilterOp.equals,
      FilterOp.notEquals,
      FilterOp.lt,
      FilterOp.lte,
      FilterOp.gt,
      FilterOp.gte,
      FilterOp.between,
    ],
    FilterFieldKind.choice => const [FilterOp.inList, FilterOp.notInList],
    FilterFieldKind.toggle => const [FilterOp.equals, FilterOp.notEquals],
    FilterFieldKind.list => const [FilterOp.inList, FilterOp.notInList],
  };
}

class FilterCondition {
  final FilterField field;
  final FilterOp op;

  /// 一般是 1 个；[FilterOp.between] 是 2 个；[FilterOp.inList] 可以多个。
  final List<String> values;
  final bool caseSensitive;

  /// 动态正文条件默认同时看转发原文；其它字段恒为 false。
  final bool matchOrig;

  const FilterCondition({
    required this.field,
    required this.op,
    required this.values,
    this.caseSensitive = false,
    bool? matchOrig,
  }) : matchOrig = field == FilterField.dynText && (matchOrig ?? true);

  /// 返回不能保存的原因，界面上直接显示这句话。
  String? problem() {
    if (!allowedOps(field).contains(op)) return '「${field.label}」不支持这个匹配方式';
    for (final value in values) {
      if (value.isEmpty) return '请填写要匹配的内容';
    }
    if (values.isEmpty) return '请填写要匹配的内容';
    if (op == FilterOp.matches || op == FilterOp.notMatches) {
      if (values.first.length > FilterRule.maxPatternLength) {
        return '正则表达式不能超过 ${FilterRule.maxPatternLength} 个字符';
      }
      if (!FilterRule.isValidPattern(values.first)) return '正则表达式写错了';
    }
    if (op.valueCount == 2) {
      if (values.length < 2) return '请填写区间的最小值和最大值';
      final min = int.tryParse(values[0]);
      final max = int.tryParse(values[1]);
      if (min == null || max == null) return '区间只能是整数';
      if (min > max) return '区间的最小值不能大于最大值';
      return _numberProblem(min) ?? _numberProblem(max);
    }
    switch (field.kind) {
      case FilterFieldKind.text:
        return null;
      case FilterFieldKind.number:
        final bound = int.tryParse(values.first);
        if (bound == null) return '这里只能填整数';
        return _numberProblem(bound);
      case FilterFieldKind.choice:
        for (final value in values) {
          final known = FilterField.optionsFor(field)
              .any((option) => option.$1 == value);
          if (!known) return '「${field.label}」没有这个选项';
        }
        return null;
      case FilterFieldKind.toggle:
        return values.first == '0' || values.first == '1' ? null : '只能选是或否';
      case FilterFieldKind.list:
        for (final value in values) {
          final uid = int.tryParse(value);
          if (uid == null || uid <= 0) return 'UID 集合里的每一项都必须是正整数';
        }
        return null;
    }
  }

  String? _numberProblem(int value) {
    if (field == FilterField.uidLength && (value < 1 || value > 19)) {
      return 'UID 位数在 1~19 之间';
    }
    if (field == FilterField.uid && value <= 0) return 'UID 必须是正整数';
    if (field == FilterField.itemId && value <= 0) return '条目 ID 必须是正整数';
    if (field == FilterField.level && (value < 0 || value > 6)) {
      return '用户等级只有 Lv0~Lv6';
    }
    return null;
  }

  String describe() {
    final matched = switch (field.kind) {
      FilterFieldKind.choice || FilterFieldKind.toggle =>
        values.map((value) => FilterField.optionLabel(field, value)).join('、'),
      FilterFieldKind.list => values.join('、'),
      _ =>
        op == FilterOp.between
            ? '${values.first}~${values.last}'
            : op == FilterOp.matches || op == FilterOp.notMatches
            ? '/${values.first}/'
            : values.first,
    };
    return '${field.label} ${op.label} $matched';
  }

  Map<String, dynamic> toJson() => {
    'field': field.name,
    'op': op.name,
    'values': values,
    if (caseSensitive && op.needsCaseSensitive) 'caseSensitive': true,
    if (field == FilterField.dynText) 'matchOrig': matchOrig,
  };

  /// 字段、操作符或值对不上时返回 null，由调用方决定丢弃还是报错。
  static FilterCondition? fromJson(Map<dynamic, dynamic> json) {
    final field = FilterField.parse(json['field']);
    final op = FilterOp.parse(json['op']);
    final raw = json['values'];
    if (field == null || op == null || raw is! List) return null;
    if (raw.any((value) => value is! String)) return null;
    final values = List<String>.from(raw, growable: false);
    final condition = FilterCondition(
      field: field,
      op: op,
      values: values,
      caseSensitive: json['caseSensitive'] == true,
      matchOrig: json['matchOrig'] is bool ? json['matchOrig'] as bool : null,
    );
    return condition.problem() == null ? condition : null;
  }
}

class FilterRule {
  final int id;
  final bool enabled;
  final Set<FilterTarget> targets;
  final List<FilterCondition> conditions;

  /// 为空表示跟随该范围在 [FilterConfig.actionFor] 里的默认动作。
  final FilterAction? action;
  final FilterSource source;

  /// null 表示旧规则或明确选择全部视频场景。
  final Set<VideoContext>? videoContexts;

  /// null 表示旧规则或明确选择全部动态场景。
  final Set<DynamicContext>? dynamicContexts;

  /// 同一来源内数字越大越先命中；不同来源之间仍按来源优先级。
  final int priority;

  const FilterRule({
    required this.id,
    required this.targets,
    required this.conditions,
    this.enabled = true,
    this.action,
    this.source = FilterSource.manual,
    this.videoContexts,
    this.dynamicContexts,
    this.priority = 0,
  });

  bool get isRegex => conditions.any(
    (condition) =>
        condition.op == FilterOp.matches || condition.op == FilterOp.notMatches,
  );

  /// 有正则条件时给出写坏的那一条源码，编辑页用来标红。
  String? get brokenPattern {
    for (final condition in conditions) {
      if ((condition.op == FilterOp.matches ||
              condition.op == FilterOp.notMatches) &&
          condition.values.isNotEmpty &&
          !isValidPattern(condition.values.first)) {
        return condition.values.first;
      }
    }
    return null;
  }

  static const maxPatternLength = 500;

  static bool isValidPattern(String source) {
    try {
      RegExp(source);
      return true;
    } on FormatException {
      return false;
    }
  }

  /// 单条规则内部的校验：范围与字段要能成立，条件本身要合法。
  String? problem() {
    if (targets.isEmpty) return '至少选一个生效范围';
    if (conditions.isEmpty) return '至少添加一个条件';
    if (targets.contains(FilterTarget.video) &&
        videoContexts != null &&
        videoContexts!.isEmpty) {
      return '至少选择一个视频生效场景';
    }
    if (targets.contains(FilterTarget.dyn) &&
        dynamicContexts != null &&
        dynamicContexts!.isEmpty) {
      return '至少选择一个动态生效场景';
    }
    for (final condition in conditions) {
      final broken = condition.problem();
      if (broken != null) return broken;
      for (final target in targets) {
        final unavailable = condition.field.unavailableReason(target);
        if (unavailable != null) return unavailable;
      }
    }
    if (brokenPattern != null) return '正则表达式写错了，先改好再保存';
    return null;
  }

  /// 这条规则是否可能盯着某个 UID，用于例外冲突提示。
  bool targetsUid(int uid) {
    for (final condition in conditions) {
      if (condition.field == FilterField.uidPattern &&
          condition.values.isNotEmpty) {
        try {
          final matched = RegExp(
            condition.values.first,
            caseSensitive: condition.caseSensitive,
          ).hasMatch('$uid');
          if ((condition.op == FilterOp.matches && matched) ||
              (condition.op == FilterOp.notMatches && !matched)) {
            return true;
          }
        } on FormatException {
          // 坏正则已在保存/导入阶段拦截，这里只做保守提示。
        }
        continue;
      }
      if (condition.field == FilterField.uidSet) {
        final listed = condition.values.any(
          (value) => int.tryParse(value) == uid,
        );
        if (condition.op == FilterOp.inList ? listed : !listed) return true;
        continue;
      }
      if (condition.field != FilterField.uid &&
          condition.field != FilterField.uidLength) {
        continue;
      }
      if (condition.values.isEmpty) continue;
      final actual = condition.field == FilterField.uid
          ? uid
          : uid.toString().length;
      if (condition.op == FilterOp.between && condition.values.length > 1) {
        final min = int.tryParse(condition.values[0]);
        final max = int.tryParse(condition.values[1]);
        if (min != null && max != null && actual >= min && actual <= max) {
          return true;
        }
        continue;
      }
      final bound = int.tryParse(condition.values.first);
      if (bound == null) continue;
      final matches = switch (condition.op) {
        FilterOp.equals => actual == bound,
        FilterOp.notEquals => actual != bound,
        FilterOp.lt => actual < bound,
        FilterOp.lte => actual <= bound,
        FilterOp.gt => actual > bound,
        FilterOp.gte => actual >= bound,
        _ => false,
      };
      if (matches) return true;
    }
    return false;
  }

  /// 规则里只要有一个字段在该范围不可用，这个范围就不能留。
  Set<FilterTarget> supportedTargets() => targets
      .where(
        (target) => conditions.every(
          (condition) => condition.field.availableFor(target),
        ),
      )
      .toSet();

  /// 设置页展示用的一行摘要。
  String get summary =>
      conditions.map((condition) => condition.describe()).join(' 且 ');

  String get actionLabel => action?.label ?? '跟随范围默认';

  Map<String, dynamic> toJson() => {
    'id': id,
    'on': enabled,
    'targets': targets.map((e) => e.name).toList(),
    'conditions': conditions.map((e) => e.toJson()).toList(),
    if (action != null) 'action': action!.name,
    'source': source.name,
    if (videoContexts != null)
      'videoContexts': videoContexts!.map((e) => e.name).toList(),
    if (dynamicContexts != null)
      'dynamicContexts': dynamicContexts!.map((e) => e.name).toList(),
    if (priority != 0) 'priority': priority,
  };

  static FilterRule? fromJson(Map<dynamic, dynamic> json) {
    final rawTargets = json['targets'];
    final targets = rawTargets is List
        ? rawTargets.map(FilterTarget.parse).whereType<FilterTarget>().toSet()
        : <FilterTarget>{};
    if (targets.isEmpty) return null;
    final conditions = _conditions(json['conditions']);
    if (conditions == null) return null;
    final rule = FilterRule(
      id: switch (json['id']) {
        final int id => id,
        final String id => int.tryParse(id) ?? 0,
        _ => 0,
      },
      enabled: json['on'] != false,
      targets: targets,
      conditions: conditions,
      action: FilterAction.parse(json['action']),
      source: FilterSource.parse(json['source']) ?? FilterSource.manual,
      videoContexts: _contexts(json['videoContexts'], VideoContext.values),
      dynamicContexts: _contexts(
        json['dynamicContexts'],
        DynamicContext.values,
      ),
      priority: switch (json['priority']) {
        final int value => value,
        final String value => int.tryParse(value) ?? 0,
        _ => 0,
      },
    );
    return rule.problem() == null ? rule : null;
  }

  static Set<T>? _contexts<T extends Enum>(Object? raw, List<T> values) {
    if (raw == null) return null;
    if (raw is! List) return <T>{};
    return <T>{
      for (final item in raw)
        for (final value in values)
          if (item == value.name) value,
    };
  }

  static List<FilterCondition>? _conditions(Object? raw) {
    if (raw is! List || raw.isEmpty) return null;
    final conditions = <FilterCondition>[];
    for (final entry in raw) {
      if (entry is! Map) return null;
      final condition = FilterCondition.fromJson(entry);
      if (condition == null) return null;
      conditions.add(condition);
    }
    return conditions;
  }
}

/// 手动例外：命中 UID 就直接放行，优先级高于所有隐藏，包括 B 站黑名单。
class FilterExempt {
  final int id;
  final int uid;

  /// 只用来显示是谁，不参与匹配（昵称可以改，按昵称放行会误放）。
  final String name;

  /// null 表示旧版本全局例外；新例外按账号隔离。
  final int? accountMid;

  const FilterExempt({
    required this.id,
    required this.uid,
    this.name = '',
    this.accountMid,
  });

  bool matchesAccount(int? mid) => accountMid == null || accountMid == mid;

  Map<String, dynamic> toJson() => {
    'id': id,
    'uid': uid,
    if (name.isNotEmpty) 'name': name,
    if (accountMid != null) 'accountMid': accountMid,
  };

  static FilterExempt? fromJson(Map<dynamic, dynamic> json) {
    final uid = switch (json['uid']) {
      final int uid => uid,
      final String uid => int.tryParse(uid),
      _ => null,
    };
    if (uid == null || uid <= 0) return null;
    return FilterExempt(
      id: json['id'] is int ? json['id'] as int : 0,
      uid: uid,
      name: json['name'] is String ? json['name'] as String : '',
      accountMid: json['accountMid'] is int ? json['accountMid'] as int : null,
    );
  }
}

class FilterConfig {
  static const currentVersion = 3;

  final int version;
  final List<FilterRule> rules;
  final List<FilterExempt> exempts;
  final List<FilterExempt> officialBlacklist;
  final int? officialAccountMid;

  /// 各范围命中后怎么显示；没设置的用 [FilterTarget.defaultAction]。
  final Map<FilterTarget, FilterAction> display;

  /// B 站黑名单镜像作用在哪些范围上，默认三个都生效。
  final Set<FilterTarget> officialTargets;

  /// 应用本地黑名单（不分账号的旧列表）作用在哪些范围上。
  final Set<FilterTarget> localTargets;

  /// 解析时被丢弃的内容，界面上要提示，不能静默。
  final List<String> warnings;

  /// 四个旧关键词 key 上次迁移时的原文，用来发现降级后又被修改的旧串。
  final Map<String, String> legacySnapshot;

  /// 作者原有隐藏项对应的内置预设规则。单独存，不写进 filterRules：
  /// 用户规则列表里不落盘，但 UI 合并显示、判定照常参与。
  final List<FilterRule> presetRules;

  static const defaultBlacklistTargets = <FilterTarget>{
    FilterTarget.reply,
    FilterTarget.video,
    FilterTarget.dyn,
  };

  const FilterConfig({
    this.version = currentVersion,
    this.rules = const [],
    this.exempts = const [],
    this.officialBlacklist = const [],
    this.officialAccountMid,
    this.display = const {},
    this.officialTargets = defaultBlacklistTargets,
    this.localTargets = defaultBlacklistTargets,
    this.warnings = const [],
    this.legacySnapshot = const {},
    this.presetRules = const [],
  });

  static const empty = FilterConfig();

  bool get isEmpty =>
      rules.isEmpty && exempts.isEmpty && officialBlacklist.isEmpty;

  FilterAction actionFor(FilterTarget target) =>
      display[target] ?? target.defaultAction;

  /// 这个范围会不会被 B 站黑名单镜像命中。
  bool officialHits(FilterTarget target) =>
      officialBlacklist.isNotEmpty && officialTargets.contains(target);

  /// 这个范围会不会被应用本地黑名单命中。
  bool localHits(FilterTarget target) => localTargets.contains(target);

  bool get hasActiveRules =>
      rules.any((rule) => rule.enabled) ||
      presetRules.any((rule) => rule.enabled) ||
      (officialBlacklist.isNotEmpty && officialTargets.isNotEmpty);

  /// UI 与判定共用的完整规则列表：预设在前，用户规则在后。
  List<FilterRule> get allRules => [...presetRules, ...rules];

  FilterConfig copyWith({
    int? version,
    List<FilterRule>? rules,
    List<FilterExempt>? exempts,
    List<FilterExempt>? officialBlacklist,
    int? officialAccountMid,
    Map<FilterTarget, FilterAction>? display,
    Set<FilterTarget>? officialTargets,
    Set<FilterTarget>? localTargets,
    List<String>? warnings,
    Map<String, String>? legacySnapshot,
    List<FilterRule>? presetRules,
  }) => FilterConfig(
    version: version ?? this.version,
    rules: rules ?? this.rules,
    exempts: exempts ?? this.exempts,
    officialBlacklist: officialBlacklist ?? this.officialBlacklist,
    officialAccountMid: officialAccountMid ?? this.officialAccountMid,
    display: display ?? this.display,
    officialTargets: officialTargets ?? this.officialTargets,
    localTargets: localTargets ?? this.localTargets,
    warnings: warnings ?? this.warnings,
    legacySnapshot: legacySnapshot ?? this.legacySnapshot,
    presetRules: presetRules ?? this.presetRules,
  );

  Map<String, dynamic> toJson() => {
    'version': version,
    'rules': rules.map((e) => e.toJson()).toList(),
    if (exempts.isNotEmpty)
      'manualExceptions': exempts.map((e) => e.toJson()).toList(),
    if (officialBlacklist.isNotEmpty)
      'officialBlacklist': officialBlacklist.map((e) => e.toJson()).toList(),
    if (officialAccountMid != null) 'officialAccountMid': officialAccountMid,
    if (display.isNotEmpty)
      'displaySettings': {
        for (final entry in display.entries) entry.key.name: entry.value.name,
      },
    if (officialTargets.length != defaultBlacklistTargets.length ||
        !officialTargets.containsAll(defaultBlacklistTargets))
      'officialTargets': officialTargets.map((e) => e.name).toList(),
    if (localTargets.length != defaultBlacklistTargets.length ||
        !localTargets.containsAll(defaultBlacklistTargets))
      'localTargets': localTargets.map((e) => e.name).toList(),
    if (legacySnapshot.isNotEmpty) 'legacySnapshot': legacySnapshot,
  };

  static FilterConfig fromJson(Map<dynamic, dynamic> json) {
    final warnings = <String>[];
    List<Map<dynamic, dynamic>> maps(Object? raw) => raw is List
        ? raw
              .whereType<Map>()
              .map((e) => Map<dynamic, dynamic>.from(e))
              .toList()
        : const [];

    final rules = <FilterRule>[];
    final rawRules = json['rules'];
    if (rawRules != null && rawRules is! List) {
      warnings.add('规则列表格式损坏，已跳过');
    }
    for (final raw in maps(rawRules)) {
      final rule = FilterRule.fromJson(raw);
      if (rule == null) {
        warnings.add('有一条规则读不出来，已跳过');
      } else {
        rules.add(rule);
      }
    }

    final exempts = <FilterExempt>[];
    final rawExempts = json['manualExceptions'] ?? json['exempts'];
    if (rawExempts != null && rawExempts is! List) {
      warnings.add('例外名单格式损坏，已跳过');
    }
    for (final raw in maps(rawExempts)) {
      final exempt = FilterExempt.fromJson(raw);
      if (exempt == null) {
        warnings.add('例外名单里有一条读不出来，已跳过');
      } else {
        exempts.add(exempt);
      }
    }

    final officialBlacklist = <FilterExempt>[];
    final rawOfficial = json['officialBlacklist'];
    if (rawOfficial != null && rawOfficial is! List) {
      warnings.add('官方黑名单格式损坏，已跳过');
    }
    for (final raw in maps(rawOfficial)) {
      final entry = FilterExempt.fromJson(raw);
      if (entry == null) {
        warnings.add('官方黑名单里有一条读不出来，已跳过');
      } else {
        officialBlacklist.add(entry);
      }
    }

    final display = <FilterTarget, FilterAction>{};
    final rawDisplay = json['displaySettings'] ?? json['display'];
    if (rawDisplay != null && rawDisplay is! Map) {
      warnings.add('显示设置格式损坏，已跳过');
    }
    if (rawDisplay is Map) {
      rawDisplay.forEach((key, value) {
        final target = FilterTarget.parse(key);
        final action = FilterAction.parse(value);
        if (target == null || action == null) {
          warnings.add('显示设置里有一项不认识，已跳过');
        } else {
          display[target] = action;
        }
      });
    }

    Set<FilterTarget> parseTargets(Object? raw, String key) {
      if (raw == null) return defaultBlacklistTargets;
      if (raw is! List) {
        warnings.add('$key 格式损坏，已按全部范围处理');
        return defaultBlacklistTargets;
      }
      return <FilterTarget>{
        for (final item in raw)
          for (final target in FilterTarget.values)
            if (item == target.name) target,
      };
    }

    final officialTargets = parseTargets(json['officialTargets'], '黑名单作用范围');
    final localTargets = parseTargets(json['localTargets'], '本地黑名单作用范围');

    final rawSnapshot = json['legacySnapshot'];
    final legacySnapshot = <String, String>{
      if (rawSnapshot is Map)
        for (final entry in rawSnapshot.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
    };

    return FilterConfig(
      version: json['version'] is int ? json['version'] as int : currentVersion,
      rules: rules,
      exempts: exempts,
      officialBlacklist: officialBlacklist,
      officialAccountMid: json['officialAccountMid'] is int
          ? json['officialAccountMid'] as int
          : null,
      display: display,
      officialTargets: officialTargets,
      localTargets: localTargets,
      warnings: warnings,
      legacySnapshot: legacySnapshot,
    );
  }

  /// 存储或导入的内容坏了就当没有规则，不能让隐藏功能整体崩掉。
  static FilterConfig tryDecode(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return FilterConfig(
          warnings: const ['保存的规则不是认得的格式，已按空规则处理'],
        );
      }
      return fromJson(decoded);
    } on Object {
      return FilterConfig(warnings: const ['保存的规则解析失败，已按空规则处理']);
    }
  }
}
