import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:flutter_test/flutter_test.dart';

FilterCondition cond(
  FilterField field,
  FilterOp op,
  List<String> values, {
  bool caseSensitive = false,
}) => FilterCondition(
  field: field,
  op: op,
  values: values,
  caseSensitive: caseSensitive,
);

FilterRule rule(
  FilterTarget target,
  FilterCondition condition, {
  int id = 1,
  FilterAction? action,
  FilterSource source = FilterSource.manual,
  Set<VideoContext>? videoContexts,
}) => FilterRule(
  id: id,
  targets: {target},
  conditions: [condition],
  action: action,
  source: source,
  videoContexts: videoContexts,
);

void main() {
  group('16 位 UID', () {
    // B 站 2022-05-31 起启用 16 位 UID，老的「9 位以内」假设会漏判。
    const uid = 1234567890123456;

    test('UID 等于能命中 16 位', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [rule(FilterTarget.video, cond(FilterField.uid, FilterOp.equals, ['$uid']))],
        ),
      );
      final result = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: uid),
      );
      expect(result.isHidden, isTrue);
    });

    test('UID 位数按 16 算，不是按整除算', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.uidLength, FilterOp.equals, ['16'])),
          ],
        ),
      );
      final hit = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: uid),
      );
      final miss = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: 123456789),
      );
      expect(hit.isHidden, isTrue);
      expect(miss.isHidden, isFalse);
    });

    test('位数区间 15-16 覆盖 16 位 UID', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.uidLength, FilterOp.between, ['15', '16'])),
          ],
        ),
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: uid),
        ).isHidden,
        isTrue,
      );
    });

    test('UID 集合里放 16 位也能命中', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.uidSet, FilterOp.inList, ['$uid'])),
          ],
        ),
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: uid),
        ).isHidden,
        isTrue,
      );
    });
  });

  group('UID 位数的边界', () {
    test('手滑填 20 位不会把整页清空', () {
      // Dart int 是 64 位补码，10^19 会溢出成负数；以前「等于 20 位」
      // 变成 uid >= 负数，恒成立，一条笔误就能藏掉所有条目。
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.uidLength, FilterOp.equals, ['20'])),
          ],
        ),
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: 1234567890123456),
        ).isHidden,
        isFalse,
      );
    });

    test('「位数大于 19」判不中任何真实 UID', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.uidLength, FilterOp.gt, ['19'])),
          ],
        ),
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: 1234567890123456),
        ).isHidden,
        isFalse,
      );
    });
  });

  group('日志截断', () {
    test('截断点落在 emoji 中间时，不会切出半个字符', () {
      // 'aaaaa😀bbb' 里 emoji 占两个 code unit，切在第 6 位就是半个。
      final clipped = FilterLog.clip('aaaaa😀bbb', 6);
      expect(clipped, 'aaaaa…');
      // 结果里不该残留孤立的高代理项
      for (var i = 0; i < clipped.length; i++) {
        final unit = clipped.codeUnitAt(i);
        if (unit >= 0xD800 && unit <= 0xDBFF) {
          expect(i + 1 < clipped.length, isTrue);
          final next = clipped.codeUnitAt(i + 1);
          expect(next >= 0xDC00 && next <= 0xDFFF, isTrue);
        }
      }
    });
  });

  group('条目 ID', () {
    test('19 位动态 id 能按条目精确命中', () {
      // 动态 id 是 19 位，超出 int32，只有 64 位 int 存得下。
      const dynId = 5123456789012345678;
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.dyn, cond(FilterField.itemId, FilterOp.equals, ['$dynId'])),
          ],
        ),
      );
      expect(
        engine.decide(
          target: FilterTarget.dyn,
          subject: const FilterSubject(uid: 1, dynId: dynId),
        ).isHidden,
        isTrue,
      );
      // 同一套规则不该把别的动态一起藏掉
      expect(
        engine.decide(
          target: FilterTarget.dyn,
          subject: const FilterSubject(uid: 1, dynId: 5123456789012345679),
        ).isHidden,
        isFalse,
      );
    });
  });

  group('黑名单来源', () {
    const uid = 42;

    test('本地黑名单命中时，来源和理由要说同一件事', () {
      final engine = FilterEngine(
        const FilterConfig(
          officialBlacklist: [FilterExempt(id: 1, uid: 42)],
        ),
      );
      // 只看应用本地名单，不要 B 站镜像
      final local = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: uid),
        blacklisted: true,
        useOfficialBlacklist: false,
      );
      expect(local.isHidden, isTrue);
      expect(local.reason, contains('本地'));
      // 理由说是本地黑名单，来源就不能写成「B 站黑名单」，否则日志自相矛盾
      expect(local.source!.label, isNot('B 站黑名单'));
    });

    test('只有 B 站名单命中时来源是 B 站', () {
      final engine = FilterEngine(
        const FilterConfig(
          officialBlacklist: [FilterExempt(id: 1, uid: 42)],
        ),
      );
      final official = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: uid),
        useOfficialBlacklist: true,
      );
      expect(official.isHidden, isTrue);
      expect(official.source, FilterSource.official);
      expect(official.reason, contains('B 站'));
    });
  });

  group('优先级', () {
    test('手动规则排在与黑名单同一条时，黑名单先', () {
      final engine = FilterEngine(
        FilterConfig(
          officialBlacklist: const [FilterExempt(id: 1, uid: 7)],
          rules: [
            rule(
              FilterTarget.video,
              cond(FilterField.uid, FilterOp.equals, ['7']),
              action: FilterAction.placeholder,
            ),
          ],
        ),
      );
      final result = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: 7),
        useOfficialBlacklist: true,
      );
      expect(result.source, FilterSource.official);
    });

    test('白名单比黑名单更早生效', () {
      final engine = FilterEngine(
        const FilterConfig(
          exempts: [FilterExempt(id: 1, uid: 7)],
          officialBlacklist: [FilterExempt(id: 2, uid: 7)],
        ),
      );
      final result = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: 7),
        useOfficialBlacklist: true,
      );
      expect(result.isHidden, isFalse);
    });

    test('规则优先级高的先赢，同优先级取更严格的动作', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            FilterRule(
              id: 1,
              targets: const {FilterTarget.video},
              conditions: [cond(FilterField.uid, FilterOp.equals, ['7'])],
              action: FilterAction.placeholder,
              priority: 1,
            ),
            FilterRule(
              id: 2,
              targets: const {FilterTarget.video},
              conditions: [cond(FilterField.uid, FilterOp.equals, ['7'])],
              action: FilterAction.placeholder,
              priority: 5,
            ),
          ],
        ),
      );
      final result = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(uid: 7),
      );
      expect(result.rule!.id, 2);
    });
  });

  group('场景作用域', () {
    test('只勾首页推荐的规则，在搜索里不生效', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(
              FilterTarget.video,
              cond(FilterField.videoTitle, FilterOp.contains, ['原神']),
              videoContexts: {VideoContext.recommend},
            ),
          ],
        ),
      );
      const subject = FilterSubject(videoTitle: '原神攻略');
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: subject,
          videoContext: VideoContext.recommend,
        ).isHidden,
        isTrue,
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: subject,
          videoContext: VideoContext.search,
        ).isHidden,
        isFalse,
      );
    });
  });

  group('缺字段', () {
    test('没有等级时，等级规则一律放行', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.level, FilterOp.lt, ['3'])),
          ],
        ),
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: 9, videoTitle: '标题'),
        ).isHidden,
        isFalse,
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: 9, level: 2),
        ).isHidden,
        isTrue,
      );
    });

    test('过期大会员不算有效会员', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.vipEffective, FilterOp.equals, ['1'])),
          ],
        ),
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: 9, vipType: 2, vipStatus: 0),
        ).isHidden,
        isFalse,
      );
      expect(
        engine.decide(
          target: FilterTarget.video,
          subject: const FilterSubject(uid: 9, vipType: 2, vipStatus: 1),
        ).isHidden,
        isTrue,
      );
    });
  });

  group('命中片段', () {
    test('包含命中时片段就是关键字本身', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.videoTitle, FilterOp.contains, ['原神'])),
          ],
        ),
      );
      final result = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(videoTitle: '【原神】新版本前瞻'),
      );
      expect(result.snippet, '原神');
    });

    test('正则命中时片段是匹配到的那一段', () {
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(
              FilterTarget.video,
              cond(FilterField.videoTitle, FilterOp.matches, [r'\d{4}年']),
            ),
          ],
        ),
      );
      final result = engine.decide(
        target: FilterTarget.video,
        subject: const FilterSubject(videoTitle: '2026年最新'),
      );
      expect(result.snippet, '2026年');
    });

    test('长标题只在命中处取片段，不会越界', () {
      final title = '${'前' * 300}原神${'后' * 300}';
      final engine = FilterEngine(
        FilterConfig(
          rules: [
            rule(FilterTarget.video, cond(FilterField.videoTitle, FilterOp.contains, ['原神'])),
          ],
        ),
      );
      final result = engine.decide(
        target: FilterTarget.video,
        subject: FilterSubject(videoTitle: title),
      );
      expect(result.snippet, '原神');
    });
  });
}
