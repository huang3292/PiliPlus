import 'dart:convert';

import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:flutter_test/flutter_test.dart';

FilterCondition cond(
  FilterField field,
  FilterOp op,
  List<String> values, {
  bool caseSensitive = false,
}) {
  return FilterCondition(
    field: field,
    op: op,
    values: values,
    caseSensitive: caseSensitive,
  );
}

FilterRule rule(
  FilterTarget target,
  FilterCondition condition, {
  int id = 1,
  bool enabled = true,
  FilterAction? action,
  FilterSource source = FilterSource.manual,
  Set<VideoContext>? videoContexts,
  Set<DynamicContext>? dynamicContexts,
}) {
  return FilterRule(
    id: id,
    targets: {target},
    conditions: [condition],
    enabled: enabled,
    action: action,
    source: source,
    videoContexts: videoContexts,
    dynamicContexts: dynamicContexts,
  );
}

FilterEngine engine(
  List<FilterRule> rules, {
  List<FilterExempt> exempts = const [],
  List<FilterExempt> officialBlacklist = const [],
  Map<FilterTarget, FilterAction> display = const {},
}) {
  return FilterEngine(
    FilterConfig(
      rules: rules,
      exempts: exempts,
      officialBlacklist: officialBlacklist,
      display: display,
    ),
  );
}

void main() {
  const video = FilterSubject(
    uid: 12345,
    nickname: 'TestUser',
    videoTitle: '这个广告真长 Hello World',
    videoZone: '影视',
  );
  const reply = FilterSubject(
    uid: 12345,
    nickname: 'TestUser',
    replyContent: '这个广告真长',
    level: 3,
  );

  group('场景与冲突优先级', () {
    test('视频规则只命中勾选场景，旧规则默认全部', () {
      final limited = engine([
        rule(
          FilterTarget.video,
          cond(FilterField.uid, FilterOp.equals, ['12345']),
          videoContexts: const {VideoContext.recommend},
        ),
      ]);
      expect(
        limited
            .decide(
              target: FilterTarget.video,
              subject: video,
              videoContext: VideoContext.recommend,
            )
            .isHidden,
        isTrue,
      );
      expect(
        limited
            .decide(
              target: FilterTarget.video,
              subject: video,
              videoContext: VideoContext.hot,
            )
            .isHidden,
        isFalse,
      );
      expect(
        engine([
              rule(
                FilterTarget.video,
                cond(FilterField.uid, FilterOp.equals, ['12345']),
              ),
            ])
            .decide(
              target: FilterTarget.video,
              subject: video,
              videoContext: VideoContext.favorite,
            )
            .isHidden,
        isTrue,
      );
    });

    test('动态规则只命中勾选场景', () {
      final limited = engine([
        rule(
          FilterTarget.dyn,
          cond(FilterField.uid, FilterOp.equals, ['12345']),
          dynamicContexts: const {DynamicContext.repost},
        ),
      ]);
      expect(
        limited
            .decide(
              target: FilterTarget.dyn,
              subject: const FilterSubject(uid: 12345),
              dynamicContext: DynamicContext.repost,
            )
            .isHidden,
        isTrue,
      );
      expect(
        limited
            .decide(
              target: FilterTarget.dyn,
              subject: const FilterSubject(uid: 12345),
              dynamicContext: DynamicContext.main,
            )
            .isHidden,
        isFalse,
      );
    });

    test('同层级多规则命中取更严格动作', () {
      final rules = [
        rule(
          FilterTarget.reply,
          cond(FilterField.uid, FilterOp.equals, ['12345']),
          id: 1,
          action: FilterAction.collapse,
        ),
        rule(
          FilterTarget.reply,
          cond(FilterField.replyContent, FilterOp.contains, ['广告']),
          id: 2,
          action: FilterAction.remove,
        ),
      ];
      expect(
        engine(rules).decide(target: FilterTarget.reply, subject: reply).action,
        FilterAction.remove,
      );
      expect(
        engine(rules.reversed.toList())
            .decide(target: FilterTarget.reply, subject: reply)
            .action,
        FilterAction.remove,
      );
    });

    test('白名单按账号隔离，旧全局例外仍兼容', () {
      final rules = [
        rule(
          FilterTarget.reply,
          cond(FilterField.uid, FilterOp.equals, ['12345']),
          action: FilterAction.remove,
        ),
      ];
      final scoped = engine(
        rules,
        exempts: const [
          FilterExempt(id: 1, uid: 12345, accountMid: 1),
        ],
      );
      expect(
        scoped
            .decide(
              target: FilterTarget.reply,
              subject: reply,
              accountMid: 1,
            )
            .isHidden,
        isFalse,
      );
      expect(
        scoped
            .decide(
              target: FilterTarget.reply,
              subject: reply,
              accountMid: 2,
            )
            .isHidden,
        isTrue,
      );
      expect(
        engine(
              rules,
              exempts: const [FilterExempt(id: 1, uid: 12345)],
            )
            .decide(
              target: FilterTarget.reply,
              subject: reply,
              accountMid: 2,
            )
            .isHidden,
        isFalse,
      );
    });
  });

  group('文本条件', () {
    test('包含默认忽略大小写', () {
      final decision = engine([
        rule(
          FilterTarget.video,
          cond(FilterField.videoTitle, FilterOp.contains, ['hello']),
        ),
      ]).decide(target: FilterTarget.video, subject: video);
      expect(decision.isHidden, isTrue);
      expect(decision.action, FilterAction.placeholder);
    });

    test('勾选区分大小写后不再误命中', () {
      expect(
        engine([
          rule(
            FilterTarget.video,
            cond(
              FilterField.videoTitle,
              FilterOp.contains,
              ['hello'],
              caseSensitive: true,
            ),
          ),
        ]).decide(target: FilterTarget.video, subject: video).isHidden,
        isFalse,
      );
    });

    test('开头/结尾/等于/不等于', () {
      bool hits(FilterOp op, List<String> values) => engine([
        rule(FilterTarget.video, cond(FilterField.videoTitle, op, values)),
      ]).decide(target: FilterTarget.video, subject: video).isHidden;
      expect(hits(FilterOp.startsWith, ['这个']), isTrue);
      expect(hits(FilterOp.endsWith, ['短']), isFalse);
      expect(hits(FilterOp.equals, ['这个广告真长 hello world']), isTrue);
      expect(hits(FilterOp.equals, ['别的标题']), isFalse);
      expect(hits(FilterOp.notEquals, ['别的标题']), isTrue);
    });

    test('正文为空时反向条件不算命中', () {
      // 「不包含」在接口没给正文时必须放行，否则整页都会被藏起来。
      expect(
        engine([
              rule(
                FilterTarget.reply,
                cond(FilterField.replyContent, FilterOp.notContains, ['广告']),
              ),
            ])
            .decide(
              target: FilterTarget.reply,
              subject: const FilterSubject(uid: 1),
            )
            .isHidden,
        isFalse,
      );
    });

    test('一条规则里的条件是「且」关系', () {
      final rules = [
        FilterRule(
          id: 1,
          targets: const {FilterTarget.reply},
          conditions: [
            cond(FilterField.replyContent, FilterOp.contains, ['广告']),
            cond(FilterField.uid, FilterOp.equals, ['999']),
          ],
        ),
      ];
      expect(
        engine(rules)
            .decide(target: FilterTarget.reply, subject: reply)
            .isHidden,
        isFalse,
      );
      expect(
        engine(rules)
            .decide(
              target: FilterTarget.reply,
              subject: const FilterSubject(uid: 999, replyContent: '广告'),
            )
            .isHidden,
        isTrue,
      );
    });

    test('写坏的正则既不隐藏也不抛', () {
      final decision = engine([
        rule(
          FilterTarget.reply,
          cond(FilterField.replyContent, FilterOp.matches, ['(']),
        ),
      ]).decide(target: FilterTarget.reply, subject: reply);
      expect(decision.isHidden, isFalse);
      expect(FilterRule.isValidPattern('('), isFalse);
      expect(FilterRule.isValidPattern('a.*'), isTrue);
    });
  });

  group('数值与枚举条件', () {
    test('等级支持比较与区间', () {
      bool level(FilterOp op, List<String> values) => engine([
        rule(FilterTarget.reply, cond(FilterField.level, op, values)),
      ]).decide(target: FilterTarget.reply, subject: reply).isHidden;
      expect(level(FilterOp.lt, ['4']), isTrue);
      expect(level(FilterOp.gte, ['3']), isTrue);
      expect(level(FilterOp.between, ['2', '6']), isTrue);
      expect(level(FilterOp.between, ['4', '6']), isFalse);
    });

    test('UID 位数从 UID 本身推出来', () {
      expect(
        engine([
          rule(
            FilterTarget.reply,
            cond(FilterField.uidLength, FilterOp.lt, ['6']),
          ),
        ]).decide(target: FilterTarget.reply, subject: reply).isHidden,
        isTrue,
      );
    });

    test('UID 位数快捷条件按数值区间判定', () {
      bool hidden(FilterOp op, List<String> values, int uid) =>
          engine([
                rule(
                  FilterTarget.reply,
                  cond(FilterField.uidLength, op, values),
                ),
              ])
              .decide(
                target: FilterTarget.reply,
                subject: FilterSubject(uid: uid),
              )
              .isHidden;
      expect(hidden(FilterOp.equals, ['5'], 12345), isTrue);
      expect(hidden(FilterOp.equals, ['5'], 123456), isFalse);
      expect(hidden(FilterOp.between, ['5', '6'], 123456), isTrue);
      expect(hidden(FilterOp.gte, ['6'], 12345), isFalse);
      expect(hidden(FilterOp.lte, ['5'], 123456), isFalse);
    });

    test('乱填的边界值不会隐藏任何东西', () {
      expect(
        engine([
          rule(
            FilterTarget.reply,
            cond(FilterField.level, FilterOp.lt, ['很高']),
          ),
        ]).decide(target: FilterTarget.reply, subject: reply).isHidden,
        isFalse,
      );
    });

    test('接口没给的字段一律放行', () {
      // 视频列表里没有等级，等级规则不能把视频全藏了。
      expect(
        engine([
          rule(FilterTarget.video, cond(FilterField.level, FilterOp.lt, ['6'])),
        ]).decide(target: FilterTarget.video, subject: video).isHidden,
        isFalse,
      );
    });

    test('认证按接口口径：<0 无、0 个人、1 机构', () {
      bool official(int? type, List<String> values) =>
          engine([
                rule(
                  FilterTarget.reply,
                  cond(FilterField.official, FilterOp.inList, values),
                ),
              ])
              .decide(
                target: FilterTarget.reply,
                subject: FilterSubject(uid: 1, officialType: type),
              )
              .isHidden;
      expect(official(-1, ['-1']), isTrue);
      expect(official(-7, ['-1']), isTrue);
      expect(official(0, ['-1']), isFalse);
      expect(official(0, ['0']), isTrue);
      expect(official(1, ['1']), isTrue);
      expect(official(null, ['-1', '0', '1']), isFalse);
    });

    test('有效大会员看 status，过期号不算', () {
      bool effective(List<String> values, {int? type, int? status}) =>
          engine([
                rule(
                  FilterTarget.reply,
                  cond(FilterField.vipEffective, FilterOp.equals, values),
                ),
              ])
              .decide(
                target: FilterTarget.reply,
                subject: FilterSubject(
                  uid: 1,
                  vipType: type,
                  vipStatus: status,
                ),
              )
              .isHidden;
      expect(effective(['1'], type: 2, status: 1), isTrue);
      expect(effective(['1'], type: 2, status: 0), isFalse);
      expect(effective(['0'], type: 2, status: 0), isTrue);
      expect(effective(['1'], type: 0, status: 0), isFalse);
      expect(effective(['0'], type: null, status: null), isFalse);
    });
  });

  group('UID 集合、条目 ID 与转发原文', () {
    test('UID 集合按列表成员判定', () {
      bool hidden(FilterOp op, List<String> values, int uid) =>
          engine([
                rule(FilterTarget.reply, cond(FilterField.uidSet, op, values)),
              ])
              .decide(
                target: FilterTarget.reply,
                subject: FilterSubject(uid: uid),
              )
              .isHidden;
      expect(hidden(FilterOp.inList, ['12345', '42'], 12345), isTrue);
      expect(hidden(FilterOp.inList, ['12345', '42'], 43), isFalse);
      expect(hidden(FilterOp.notInList, ['12345', '42'], 43), isTrue);
      expect(hidden(FilterOp.notInList, ['12345', '42'], 42), isFalse);
    });

    test('条目 ID 按范围取，不会跨类型误命中', () {
      final one = rule(
        FilterTarget.reply,
        cond(FilterField.itemId, FilterOp.equals, ['99']),
        source: FilterSource.local,
      );
      expect(
        engine([one])
            .decide(
              target: FilterTarget.reply,
              subject: const FilterSubject(replyId: 99, videoId: 100),
            )
            .isHidden,
        isTrue,
      );
      expect(
        engine([one])
            .decide(
              target: FilterTarget.video,
              subject: const FilterSubject(replyId: 99, videoId: 100),
            )
            .isHidden,
        isFalse,
      );
    });

    test('动态正文默认同时匹配转发原文，也可以关掉', () {
      FilterCondition condition({bool matchOrig = true}) => FilterCondition(
        field: FilterField.dynText,
        op: FilterOp.contains,
        values: ['剧透'],
        matchOrig: matchOrig,
      );
      const subject = FilterSubject(dynText: '正文', dynOrigText: '转发里有剧透');
      expect(
        FilterCondition(
          field: FilterField.dynText,
          op: FilterOp.contains,
          values: ['剧透'],
        ).matchOrig,
        isTrue,
      );
      expect(
        engine([rule(FilterTarget.dyn, condition())])
            .decide(target: FilterTarget.dyn, subject: subject)
            .isHidden,
        isTrue,
      );
      expect(
        engine([rule(FilterTarget.dyn, condition(matchOrig: false))])
            .decide(target: FilterTarget.dyn, subject: subject)
            .isHidden,
        isFalse,
      );
      expect(
        engine([
              rule(
                FilterTarget.dyn,
                FilterCondition(
                  field: FilterField.dynText,
                  op: FilterOp.notContains,
                  values: ['剧透'],
                ),
              ),
            ])
            .decide(
              target: FilterTarget.dyn,
              subject: const FilterSubject(dynText: '', dynOrigText: ''),
            )
            .isHidden,
        isFalse,
      );
    });

    test('UID 集合和条目 ID 的校验', () {
      expect(
        cond(FilterField.uidSet, FilterOp.inList, ['1', '0']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.uidSet, FilterOp.inList, ['1', '2']).problem(),
        isNull,
      );
      expect(
        cond(FilterField.itemId, FilterOp.equals, ['0']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.itemId, FilterOp.equals, ['99']).problem(),
        isNull,
      );
    });

    test('旧 UID 正则按 UID 文本匹配', () {
      final one = rule(
        FilterTarget.reply,
        cond(FilterField.uidPattern, FilterOp.matches, ['^12']),
      );
      expect(
        engine([one])
            .decide(
              target: FilterTarget.reply,
              subject: const FilterSubject(uid: 123),
            )
            .isHidden,
        isTrue,
      );
      expect(
        engine([one])
            .decide(
              target: FilterTarget.reply,
              subject: const FilterSubject(uid: 0),
            )
            .isHidden,
        isFalse,
      );
    });
  });

  group('判定顺序', () {
    final blacklist = rule(
      FilterTarget.reply,
      cond(FilterField.nickname, FilterOp.contains, ['Test']),
    );
    final explicit = rule(
      FilterTarget.reply,
      cond(FilterField.uid, FilterOp.equals, ['12345']),
      id: 2,
      source: FilterSource.local,
    );

    test('例外名单高于一切，包括明确隐藏与 B 站黑名单', () {
      final decision = engine(
        [blacklist, explicit],
        exempts: const [FilterExempt(id: 9, uid: 12345)],
      ).decide(target: FilterTarget.reply, subject: reply, blacklisted: true);
      expect(decision.isHidden, isFalse);
    });

    test('条目里明确的隐藏优先于 B 站黑名单，用的是那条规则的动作', () {
      final decision = engine([
        rule(
          FilterTarget.reply,
          cond(FilterField.uid, FilterOp.equals, ['12345']),
          source: FilterSource.local,
          action: FilterAction.placeholder,
        ),
      ]).decide(target: FilterTarget.reply, subject: reply, blacklisted: true);
      expect(decision.source, FilterSource.local);
      expect(decision.action, FilterAction.placeholder);
    });

    test('黑名单高于通用规则', () {
      final decision = engine([
        rule(
          FilterTarget.reply,
          cond(FilterField.nickname, FilterOp.contains, ['Test']),
          action: FilterAction.placeholder,
        ),
      ]).decide(target: FilterTarget.reply, subject: reply, blacklisted: true);
      // 这里只开本地名单（blacklisted: true，没有 officialBlacklist），
      // 所以来源只能是 localBlacklist；以前一律写成 official，
      // 日志里会出现「理由是本地黑名单、来源是 B 站黑名单」。
      expect(decision.source, FilterSource.localBlacklist);
      expect(decision.action, FilterAction.collapse);
    });

    test('持久化的官方黑名单也走同一条流水线', () {
      final decision = engine(
        [blacklist],
        officialBlacklist: const [FilterExempt(id: 1, uid: 12345)],
      ).decide(target: FilterTarget.reply, subject: reply);
      expect(decision.source, FilterSource.official);
      expect(decision.action, FilterAction.collapse);
    });

    test('切换账号后不应用旧账号的官方黑名单镜像', () {
      final decision =
          engine(
            [],
            officialBlacklist: const [FilterExempt(id: 1, uid: 12345)],
          ).decide(
            target: FilterTarget.reply,
            subject: reply,
            useOfficialBlacklist: false,
          );
      expect(decision.isHidden, isFalse);
    });

    test('通用规则高于迁移来的旧关键词', () {
      final legacy = rule(
        FilterTarget.reply,
        cond(FilterField.nickname, FilterOp.contains, ['Test']),
        id: 2,
        source: FilterSource.legacy,
      );
      final decision = engine([blacklist, legacy]).decide(
        target: FilterTarget.reply,
        subject: reply,
      );
      expect(decision.source, FilterSource.manual);
    });

    test('只有旧关键词规则命中时说明写得很清楚', () {
      final legacy = rule(
        FilterTarget.reply,
        cond(FilterField.nickname, FilterOp.contains, ['Test']),
        source: FilterSource.legacy,
      );
      final decision = engine([legacy]).decide(
        target: FilterTarget.reply,
        subject: reply,
      );
      expect(decision.isHidden, isTrue);
      expect(decision.source, FilterSource.legacy);
      expect(decision.reason, contains('旧关键词'));
    });

    test('停用与别的范围都不参与', () {
      final off = rule(
        FilterTarget.reply,
        cond(FilterField.nickname, FilterOp.contains, ['Test']),
        enabled: false,
      );
      expect(
        engine([off])
            .decide(target: FilterTarget.reply, subject: reply)
            .isHidden,
        isFalse,
      );
      expect(engine([off]).hasActiveRules, isFalse);
      expect(
        engine([blacklist])
            .decide(target: FilterTarget.dyn, subject: reply)
            .isHidden,
        isFalse,
      );
    });
  });

  group('显示动作', () {
    final any = rule(
      FilterTarget.video,
      cond(FilterField.videoTitle, FilterOp.contains, ['广告']),
    );

    test('评论默认折叠，其它默认占位', () {
      expect(FilterTarget.reply.defaultAction, FilterAction.collapse);
      expect(FilterTarget.video.defaultAction, FilterAction.placeholder);
      expect(
        engine([
              FilterRule(
                id: 1,
                targets: const {FilterTarget.dyn},
                conditions: [
                  cond(FilterField.dynText, FilterOp.contains, ['广告']),
                ],
              ),
            ])
            .decide(
              target: FilterTarget.dyn,
              subject: const FilterSubject(dynText: '广告'),
            )
            .action,
        FilterAction.placeholder,
      );
    });

    test('范围设置覆盖默认', () {
      expect(
        engine(
          [any],
          display: {FilterTarget.video: FilterAction.remove},
        ).decide(target: FilterTarget.video, subject: video).shouldRemove,
        isTrue,
      );
    });

    test('单条规则的动作覆盖范围设置', () {
      final one = rule(
        FilterTarget.video,
        cond(FilterField.videoTitle, FilterOp.contains, ['广告']),
        action: FilterAction.collapse,
      );
      expect(
        engine(
          [one],
          display: {FilterTarget.video: FilterAction.remove},
        ).decide(target: FilterTarget.video, subject: video).action,
        FilterAction.collapse,
      );
    });
  });

  group('编辑期的校验', () {
    test('等级只有 Lv0~Lv6', () {
      expect(cond(FilterField.level, FilterOp.lt, ['7']).problem(), isNotNull);
      expect(cond(FilterField.level, FilterOp.lt, ['3']).problem(), isNull);
    });

    test('UID 位数只做合理的位数校验', () {
      expect(
        cond(FilterField.uidLength, FilterOp.lt, ['6']).describe(),
        'UID 位数 小于 6',
      );
      expect(
        cond(FilterField.uidLength, FilterOp.gt, ['0']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.uidLength, FilterOp.gt, ['20']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.uidLength, FilterOp.gt, ['19']).problem(),
        isNull,
      );
      expect(
        cond(FilterField.uidLength, FilterOp.equals, ['9']).problem(),
        isNull,
      );
    });

    test('UID 只接受正整数', () {
      expect(
        cond(FilterField.uid, FilterOp.equals, ['0']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.uid, FilterOp.equals, ['-1']).problem(),
        isNotNull,
      );
      expect(cond(FilterField.uid, FilterOp.equals, ['1']).problem(), isNull);
      expect(
        cond(FilterField.uid, FilterOp.between, ['0', '9']).problem(),
        isNotNull,
      );
    });

    test('正则校验语法并有长度上限', () {
      expect(
        cond(FilterField.replyContent, FilterOp.matches, ['(']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.replyContent, FilterOp.matches, ['a' * 501]).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.replyContent, FilterOp.matches, ['a' * 500]).problem(),
        isNull,
      );
    });

    test('区间要两个数且前小后大', () {
      expect(
        cond(FilterField.level, FilterOp.between, ['3']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.level, FilterOp.between, ['5', '2']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.level, FilterOp.between, ['2', '5']).problem(),
        isNull,
      );
    });

    test('认证只能选接口里有的编号', () {
      expect(
        cond(FilterField.official, FilterOp.inList, ['9']).problem(),
        isNotNull,
      );
      expect(
        cond(FilterField.official, FilterOp.inList, ['-1', '1']).problem(),
        isNull,
      );
    });

    test('该范围取不到的字段不给保存', () {
      // 用「评论正文」当例子：视频卡片里根本没有评论，这个组合必须拦住。
      // （等级/认证/会员对视频是合法的，见下一条，别再拿它当反例。）
      final bad = rule(
        FilterTarget.video,
        cond(FilterField.replyContent, FilterOp.contains, ['剧透']),
      );
      expect(bad.problem(), contains('评论正文'));
      expect(bad.supportedTargets(), isEmpty);
    });

    test('视频范围可以按等级/认证/会员建规则', () {
      // 首页推荐接口不返回这些字段，靠 AuthorProfileCache 按 mid 补查名片，
      // 所以编辑期不该再拦。这条用例防止有人把可用范围改回「视频不支持」。
      final ok = rule(
        FilterTarget.video,
        cond(FilterField.level, FilterOp.lt, ['2']),
      );
      expect(ok.problem(), isNull);
      expect(ok.supportedTargets(), contains(FilterTarget.video));
    });

    test('视频列表里没有正文之外的评论字段', () {
      expect(
        FilterField.replyContent.availableFor(FilterTarget.video),
        isFalse,
      );
      expect(FilterField.videoZone.availableFor(FilterTarget.video), isTrue);
      expect(FilterField.dynOrigText.availableFor(FilterTarget.dyn), isTrue);
    });

    test('例外冲突能识别单 UID、区间和 UID 集合', () {
      final single = rule(
        FilterTarget.reply,
        cond(FilterField.uid, FilterOp.equals, ['42']),
      );
      final range = rule(
        FilterTarget.reply,
        cond(FilterField.uid, FilterOp.between, ['40', '50']),
      );
      final set = rule(
        FilterTarget.reply,
        cond(FilterField.uidSet, FilterOp.inList, ['7', '42']),
      );
      final greater = rule(
        FilterTarget.reply,
        cond(FilterField.uid, FilterOp.gt, ['40']),
      );
      final notInSet = rule(
        FilterTarget.reply,
        cond(FilterField.uidSet, FilterOp.notInList, ['7']),
      );
      expect(single.targetsUid(42), isTrue);
      expect(range.targetsUid(45), isTrue);
      expect(set.targetsUid(42), isTrue);
      expect(greater.targetsUid(45), isTrue);
      expect(notInSet.targetsUid(42), isTrue);
      expect(single.targetsUid(43), isFalse);
    });
  });

  group('存储与导入', () {
    test('规则能原样存回去，来源和动态开关不丢', () {
      final config = FilterConfig(
        rules: [
          FilterRule(
            id: 1,
            targets: const {FilterTarget.reply, FilterTarget.dyn},
            conditions: [
              cond(FilterField.nickname, FilterOp.contains, ['剧透']),
              cond(FilterField.uid, FilterOp.between, ['1', '9999']),
            ],
            action: FilterAction.remove,
            dynamicContexts: const {DynamicContext.main, DynamicContext.repost},
          ),
          FilterRule(
            id: 4,
            targets: const {FilterTarget.dyn},
            source: FilterSource.local,
            conditions: [
              FilterCondition(
                field: FilterField.dynText,
                op: FilterOp.contains,
                values: ['转发'],
                matchOrig: false,
              ),
            ],
          ),
          FilterRule(
            id: 5,
            targets: const {FilterTarget.reply},
            source: FilterSource.local,
            conditions: [
              cond(FilterField.uidSet, FilterOp.inList, ['1', '2']),
              cond(FilterField.itemId, FilterOp.equals, ['99']),
            ],
          ),
        ],
        exempts: const [
          FilterExempt(id: 2, uid: 42, name: '好友', accountMid: 123),
        ],
        officialBlacklist: const [FilterExempt(id: 3, uid: 99, name: '黑名单')],
        officialAccountMid: 123,
        display: const {FilterTarget.video: FilterAction.remove},
        legacySnapshot: const {'banWordForReply': '剧透'},
      );
      final decoded = FilterConfig.fromJson(
        jsonDecode(jsonEncode(config)) as Map,
      );
      expect(decoded.version, FilterConfig.currentVersion);
      expect(decoded.rules, hasLength(3));
      expect(decoded.rules.first.targets, {
        FilterTarget.reply,
        FilterTarget.dyn,
      });
      expect(decoded.rules.first.conditions, hasLength(2));
      expect(decoded.rules.first.action, FilterAction.remove);
      expect(decoded.rules.first.dynamicContexts, {
        DynamicContext.main,
        DynamicContext.repost,
      });
      expect(decoded.rules[1].source, FilterSource.local);
      expect(decoded.rules[1].conditions.single.matchOrig, isFalse);
      expect(decoded.rules.last.conditions.first.field, FilterField.uidSet);
      expect(decoded.rules.last.conditions.last.field, FilterField.itemId);
      expect(decoded.exempts.single.name, '好友');
      expect(decoded.exempts.single.accountMid, 123);
      expect(decoded.officialBlacklist.single.uid, 99);
      expect(decoded.officialAccountMid, 123);
      expect(decoded.legacySnapshot['banWordForReply'], '剧透');
      expect(decoded.actionFor(FilterTarget.video), FilterAction.remove);
      expect(decoded.actionFor(FilterTarget.reply), FilterAction.collapse);
    });

    test('视频场景和动态场景能原样存回去', () {
      final config = FilterConfig(
        rules: [
          FilterRule(
            id: 1,
            targets: const {FilterTarget.video, FilterTarget.dyn},
            conditions: [
              cond(FilterField.uid, FilterOp.equals, ['1']),
            ],
            videoContexts: const {VideoContext.search, VideoContext.space},
            dynamicContexts: const {DynamicContext.search},
          ),
        ],
      );
      final decoded = FilterConfig.fromJson(
        jsonDecode(jsonEncode(config)) as Map,
      );
      expect(decoded.rules.single.videoContexts, {
        VideoContext.search,
        VideoContext.space,
      });
      expect(decoded.rules.single.dynamicContexts, {DynamicContext.search});
    });

    test('旧 v2 规则缺少场景字段时按全部场景', () {
      final decoded = FilterConfig.fromJson({
        'version': 2,
        'rules': [
          {
            'targets': ['video', 'dyn'],
            'conditions': [
              {
                'field': 'uid',
                'op': 'equals',
                'values': ['1'],
              },
            ],
          },
        ],
      });
      expect(decoded.rules.single.videoContexts, isNull);
      expect(decoded.rules.single.dynamicContexts, isNull);
      expect(decoded.rules.single.problem(), isNull);
    });

    test('认不出的字段丢掉并留下说明', () {
      final decoded = FilterConfig.fromJson({
        'version': 2,
        'rules': [
          {
            'targets': ['reply'],
            'conditions': [
              {
                'field': 'nope',
                'op': 'contains',
                'values': ['x'],
              },
            ],
          },
          {
            'targets': ['nope'],
            'conditions': [
              {
                'field': 'videoTitle',
                'op': 'contains',
                'values': ['x'],
              },
            ],
          },
          {
            'targets': ['reply'],
            'conditions': [
              {
                'field': 'replyContent',
                'op': 'contains',
                'values': [''],
              },
            ],
          },
          {
            'targets': ['reply'],
            'conditions': [
              {
                'field': 'nickname',
                'op': 'contains',
                'values': ['ok'],
              },
            ],
          },
        ],
        'manualExceptions': [
          {'uid': 0},
          {'uid': '77', 'name': '回来再改昵称也拦不住'},
        ],
      });
      expect(decoded.rules.map((e) => e.summary), ['昵称 包含 ok']);
      expect(decoded.exempts.map((e) => e.uid), [77]);
      expect(decoded.warnings, isNotEmpty);
    });

    test('坏了的存储按没有规则处理，不崩', () {
      expect(FilterConfig.tryDecode('{ not json').isEmpty, isTrue);
      expect(FilterConfig.tryDecode('').isEmpty, isTrue);
      expect(FilterConfig.tryDecode('[]').isEmpty, isTrue);
      expect(FilterConfig.tryDecode('{"rules":"nope"}').isEmpty, isTrue);
      expect(FilterConfig.tryDecode('{"rules":[]}').isEmpty, isTrue);
      expect(FilterConfig.tryDecode('{"rules":"nope"}').warnings, isNotEmpty);
    });

    test('容器类型不对不会抛，坏规则会被跳过并说明', () {
      final decoded = FilterConfig.fromJson({
        'version': 2,
        'rules': [
          {'targets': 'reply', 'conditions': 'nope'},
          {
            'targets': ['reply'],
            'conditions': [
              {
                'field': 'replyContent',
                'op': 'matches',
                'values': ['('],
              },
            ],
          },
          {
            'targets': ['video'],
            'conditions': [
              {
                'field': 'replyContent',
                'op': 'contains',
                'values': ['x'],
              },
            ],
          },
        ],
        'manualExceptions': 'nope',
        'displaySettings': 'nope',
      });
      expect(decoded.rules, isEmpty);
      expect(decoded.warnings.length, greaterThanOrEqualTo(3));
    });

    test('一条条件坏了就拒绝整条规则，不能悄悄削弱', () {
      final decoded = FilterConfig.fromJson({
        'version': 2,
        'rules': [
          {
            'targets': ['reply'],
            'conditions': [
              {
                'field': 'uid',
                'op': 'equals',
                'values': ['42'],
              },
              {
                'field': 'replyContent',
                'op': 'notContains',
                'values': [''],
              },
            ],
          },
          {
            'targets': ['reply'],
            'conditions': [
              {
                'field': 'uid',
                'op': 'equals',
                'values': ['123', 456],
              },
            ],
          },
        ],
      });
      expect(decoded.rules, isEmpty);
      expect(decoded.warnings, isNotEmpty);
    });
  });

  group('摘要与试算', () {
    test('每条规则一句话说清', () {
      expect(
        rule(
          FilterTarget.reply,
          cond(FilterField.nickname, FilterOp.contains, ['广告']),
        ).summary,
        '昵称 包含 广告',
      );
      expect(
        cond(FilterField.level, FilterOp.lt, ['2']).describe(),
        '用户等级 小于 2',
      );
      expect(
        cond(FilterField.videoTitle, FilterOp.matches, [r'试.*']).describe(),
        '视频标题 正则匹配 /试.*/',
      );
      expect(
        cond(FilterField.official, FilterOp.inList, ['1']).describe(),
        '认证状态 属于 机构认证',
      );
      expect(
        FilterRule(
          id: 1,
          targets: const {FilterTarget.reply},
          conditions: [
            cond(FilterField.replyContent, FilterOp.contains, ['剧透']),
            cond(FilterField.uid, FilterOp.notEquals, ['1']),
          ],
        ).summary,
        '评论正文 包含 剧透 且 UID 不等于 1',
      );
      expect(
        rule(
          FilterTarget.reply,
          cond(FilterField.level, FilterOp.lt, ['2']),
        ).actionLabel,
        '跟随范围默认',
      );
    });

    test('编辑页的试算按范围分别给结论', () {
      final one = engine([
        rule(
          FilterTarget.reply,
          cond(FilterField.nickname, FilterOp.contains, ['广告']),
        ),
      ]);
      expect(
        one.preview(target: FilterTarget.reply, sample: '广告').isHidden,
        isTrue,
      );
      expect(
        one.preview(target: FilterTarget.video, sample: '广告').isHidden,
        isFalse,
      );
      expect(
        engine([
          rule(
            FilterTarget.video,
            cond(FilterField.uid, FilterOp.equals, ['123']),
          ),
        ]).preview(target: FilterTarget.video, sample: '123').isHidden,
        isTrue,
      );
    });
  });

  group('预设用到的字段', () {
    filterRule(
      int id,
      FilterTarget target,
      FilterCondition condition, {
      Set<VideoContext>? videoContexts,
      Set<DynamicContext>? dynamicContexts,
    }) => rule(
      target,
      condition,
      id: id,
      action: FilterAction.remove,
      source: FilterSource.preset,
      videoContexts: videoContexts,
      dynamicContexts: dynamicContexts,
    );

    test('点赞率/播放量/时长按阈值命中，缺字段放行', () {
      final e = engine([
        filterRule(
          1,
          FilterTarget.video,
          cond(FilterField.videoLikeRatio, FilterOp.lt, ['2']),
        ),
        filterRule(
          2,
          FilterTarget.video,
          cond(FilterField.videoView, FilterOp.lt, ['50']),
        ),
        filterRule(
          3,
          FilterTarget.video,
          cond(FilterField.videoDuration, FilterOp.lt, ['30']),
        ),
      ]);
      FilterDecision judge({int? ratio, int? view, int? duration}) => e.decide(
        target: FilterTarget.video,
        subject: FilterSubject(
          uid: 1,
          videoId: 2,
          videoLikeRatio: ratio,
          videoView: view,
          videoDuration: duration,
        ),
        videoContext: VideoContext.recommend,
      );

      // 1.9% 取整成 1，低于 2% 命中；和作者原来的 like*100 < 阈值*view 等价。
      expect(judge(ratio: 1, view: 1000, duration: 60).rule?.id, 1);
      expect(judge(ratio: 2, view: 1000, duration: 60).isHidden, isFalse);
      expect(judge(ratio: 5, view: 49, duration: 60).rule?.id, 2);
      expect(judge(ratio: 5, view: 1000, duration: 29).rule?.id, 3);
      expect(judge(ratio: 5, view: 1000, duration: 30).isHidden, isFalse);
      // 三个字段都没有（接口没给）时一条都不命中。
      expect(judge().isHidden, isFalse);
    });

    test('阈值预设只在指定场景生效，别的列表照常显示', () {
      final e = engine([
        filterRule(
          1,
          FilterTarget.video,
          cond(FilterField.videoView, FilterOp.lt, ['50']),
          videoContexts: const {
            VideoContext.recommend,
            VideoContext.hot,
            VideoContext.related,
          },
        ),
      ]);
      FilterDecision judge(VideoContext context) => e.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: 1, videoId: 2, videoView: 10),
        videoContext: context,
      );
      expect(judge(VideoContext.recommend).isHidden, isTrue);
      expect(judge(VideoContext.hot).isHidden, isTrue);
      expect(judge(VideoContext.related).isHidden, isTrue);
      expect(judge(VideoContext.favorite).isHidden, isFalse);
      expect(judge(VideoContext.space).isHidden, isFalse);
    });

    test('带货评论/动态按调用方给的布尔值判定', () {
      final e = engine([
        filterRule(
          1,
          FilterTarget.reply,
          cond(FilterField.replyIsGoods, FilterOp.equals, ['1']),
        ),
        filterRule(
          2,
          FilterTarget.dyn,
          cond(FilterField.dynIsGoods, FilterOp.equals, ['1']),
        ),
      ]);
      FilterDecision reply(bool? goods) => e.decide(
        target: FilterTarget.reply,
        subject: FilterSubject(uid: 1, replyId: 2, replyContent: '看这个', replyIsGoods: goods),
      );
      expect(reply(true).rule?.id, 1);
      expect(reply(false).isHidden, isFalse);
      // 接口没给这个字段就放行，不能因为默认 false 就当成「不是带货」。
      expect(reply(null).isHidden, isFalse);
      expect(
        e.decide(
          target: FilterTarget.dyn,
          subject: const FilterSubject(uid: 1, dynId: 3, dynIsGoods: true),
        ).rule?.id,
        2,
      );
    });

    test('复制简介：两侧都有内容才比对，缺一侧放行', () {
      final e = engine([
        filterRule(
          1,
          FilterTarget.reply,
          cond(FilterField.replyEqualsIntro, FilterOp.equals, ['1']),
        ),
      ]);
      FilterDecision reply(String? message, String? intro) => e.decide(
        target: FilterTarget.reply,
        subject: FilterSubject(
          uid: 1,
          replyId: 2,
          replyContent: message,
          videoIntro: intro,
        ),
      );
      expect(reply('复制的简介', '复制的简介').isHidden, isTrue);
      expect(reply(' 复制的简介 ', '复制的简介').isHidden, isTrue);
      expect(reply('自己写的', '复制的简介').isHidden, isFalse);
      // 简介没拿到（详情页还没回来）时不能把评论全藏了。
      expect(reply('复制的简介', null).isHidden, isFalse);
      expect(reply(null, '复制的简介').isHidden, isFalse);
    });
  });
}
