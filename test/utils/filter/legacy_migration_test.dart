import 'package:PiliPlus/utils/filter/filter_migration.dart';
import 'package:PiliPlus/utils/filter/filter_presets.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/legacy_ban_word.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('旧关键词安全拆分', () {
    test('只拆顶层竖线', () {
      expect(LegacyBanWord.split('a|b|c'), ['a', 'b', 'c']);
      expect(
        LegacyBanWord.split(r'(a|b)|[c|d]|e\|f'),
        [r'(a|b)', r'[c|d]', r'e\|f'],
      );
    });

    test('空分支和有效空格不丢', () {
      expect(LegacyBanWord.split('广告||测试'), ['广告', '(?:)', '测试']);
      expect(LegacyBanWord.split('|广告|'), ['(?:)', '广告', '(?:)']);
      expect(LegacyBanWord.split(' a | b '), [' a ', ' b ']);
    });

    test('普通文字和正则分别迁移', () {
      expect(LegacyBanWord.asPlainText('hello'), 'hello');
      expect(LegacyBanWord.asPlainText(r'a\.b'), 'a.b');
      expect(LegacyBanWord.asPlainText(r'a.b'), isNull);
      expect(LegacyBanWord.asPlainText(r'\d'), isNull);
      expect(LegacyBanWord.asPlainText(r'\bfoo\b'), isNull);
      expect(LegacyBanWord.asPlainText(r'\x41'), isNull);
      expect(LegacyBanWord.asPlainText(r'\u0041'), isNull);
      expect(LegacyBanWord.asPlainText(r'\1'), isNull);
    });
  });

  group('旧关键词迁移到 v2', () {
    test('四个 key 按各自字段落盘，动态默认看转发原文', () {
      final result = FilterMigration.mergeLegacy(FilterConfig.empty, {
        'banWordForReply': '剧透|广告',
        'banWordForRecommend': '标题',
        'banWordForZone': '动画',
        'banWordForDyn': '动态',
      });
      expect(result.changed, isTrue);
      expect(result.config.rules, hasLength(5));
      expect(
        result.config.rules.map((rule) => rule.conditions.single.field),
        containsAll([
          FilterField.replyContent,
          FilterField.videoTitle,
          FilterField.videoZone,
          FilterField.dynText,
        ]),
      );
      final dyn = result.config.rules.last;
      expect(dyn.source, FilterSource.legacy);
      expect(dyn.conditions.single.matchOrig, isTrue);
      expect(result.config.legacySnapshot['banWordForZone'], '动画');
      expect(result.config.warnings, isNotEmpty);
    });

    test('相同旧串不会重复迁移', () {
      final values = {'banWordForReply': '剧透|广告'};
      final first = FilterMigration.mergeLegacy(FilterConfig.empty, values);
      final second = FilterMigration.mergeLegacy(first.config, values);
      expect(second.changed, isFalse);
      expect(second.config.rules, hasLength(2));
    });

    test('旧串后来新增内容只合并新片段', () {
      final first = FilterMigration.mergeLegacy(FilterConfig.empty, {
        'banWordForReply': '剧透',
      });
      final second = FilterMigration.mergeLegacy(first.config, {
        'banWordForReply': '剧透|广告',
      });
      expect(second.changed, isTrue);
      expect(second.config.rules, hasLength(2));
      expect(second.config.legacySnapshot['banWordForReply'], '剧透|广告');
    });

    test('用户删掉的旧片段不会因为追加新词复活', () {
      final first = FilterMigration.mergeLegacy(FilterConfig.empty, {
        'banWordForReply': '剧透',
      });
      final second = FilterMigration.mergeLegacy(
        first.config.copyWith(rules: const []),
        {'banWordForReply': '剧透|广告'},
      );
      expect(second.config.rules, hasLength(1));
      expect(second.config.rules.single.conditions.single.values.single, '广告');
    });

    test('停用的同条件规则不会顶掉启用的迁移规则', () {
      final disabled = FilterRule(
        id: 1,
        enabled: false,
        targets: const {FilterTarget.reply},
        conditions: [
          FilterCondition(
            field: FilterField.replyContent,
            op: FilterOp.contains,
            values: ['剧透'],
          ),
        ],
      );
      final result = FilterMigration.mergeLegacy(
        FilterConfig(rules: [disabled]),
        {'banWordForReply': '剧透'},
      );
      expect(result.config.rules, hasLength(2));
      expect(result.config.rules.last.enabled, isTrue);
    });

    test('坏正则片段跳过并留下说明', () {
      final result = FilterMigration.mergeLegacy(FilterConfig.empty, {
        'banWordForReply': '正常|(',
      });
      expect(result.config.rules, hasLength(1));
      expect(
        result.config.warnings.any((note) => note.contains('读不出来')),
        isTrue,
      );
    });

    test('空分支迁成匹配任意内容的规则', () {
      final result = FilterMigration.mergeLegacy(FilterConfig.empty, {
        'banWordForReply': '广告||测试',
      });
      expect(result.config.rules, hasLength(3));
      final empty = result.config.rules.singleWhere(
        (rule) => rule.conditions.single.values.single == '(?:)',
      );
      expect(empty.conditions.single.op, FilterOp.matches);
    });

    test('迁移 ID 不会和例外/官方名单撞车', () {
      final result = FilterMigration.mergeLegacy(
        FilterConfig(
          exempts: const [FilterExempt(id: 10, uid: 1)],
          officialBlacklist: const [FilterExempt(id: 20, uid: 2)],
        ),
        {'banWordForReply': '剧透'},
      );
      expect(result.config.rules.single.id, 21);
    });
  });

  group('旧评论开关 → 内置预设', () {
    /// 旧开关值可能是 bool / int / 字符串，统一按「开过没有」判断。
    FilterRule presetOf(int id, Object? legacy) {
      final preset = FilterPresets.all.firstWhere((e) => e.id == id);
      return FilterPresets.ruleFor(
        preset,
        legacyValue: legacy,
        enabled: FilterPresets.wasEnabled(preset, legacy),
      );
    }

    test('三个评论预设都是内置来源、动作是完全隐藏', () {
      for (final id in const [
        FilterPresetIds.antiGoodsReply,
        FilterPresetIds.atOnlyReply,
        FilterPresetIds.atCountReply,
      ]) {
        final rule = presetOf(id, true);
        expect(rule.targets.single, FilterTarget.reply);
        expect(rule.source, FilterSource.preset);
        // 旧开关本来就是「不显示」，不能跟着评论默认的折叠走。
        expect(rule.action, FilterAction.remove);
      }
    });

    test('旧开关开着才默认启用，没设置过则默认关', () {
      expect(presetOf(FilterPresetIds.antiGoodsReply, true).enabled, isTrue);
      expect(presetOf(FilterPresetIds.antiGoodsReply, false).enabled, isFalse);
      expect(presetOf(FilterPresetIds.antiGoodsReply, null).enabled, isFalse);
      // 阈值类：> 0 才算开过。
      expect(presetOf(FilterPresetIds.playVideo, 50).enabled, isTrue);
      expect(presetOf(FilterPresetIds.playVideo, 0).enabled, isFalse);
    });

    test('阈值类预设沿用旧档位，没设置过落到默认档', () {
      final kept = presetOf(FilterPresetIds.durationVideo, 60);
      expect(kept.conditions.single.values.single, '60');
      final fallback = presetOf(FilterPresetIds.durationVideo, 0);
      expect(fallback.conditions.single.values.single, '30');
    });

    test('只含 @ 的正则认得子评论前缀，不误伤正常评论', () {
      final re = RegExp(
        presetOf(
          FilterPresetIds.atOnlyReply,
          true,
        ).conditions.single.values.single,
      );
      expect(re.hasMatch('@张三 @李四'), isTrue);
      expect(re.hasMatch('  @张三  '), isTrue);
      expect(re.hasMatch('回复 @张三 : @李四'), isTrue);
      expect(re.hasMatch('@张三 说得对'), isFalse);
      expect(re.hasMatch('看这个'), isFalse);
    });

    test('@ 数量按阈值生成，少于阈值不命中', () {
      final re = RegExp(
        presetOf(
          FilterPresetIds.atCountReply,
          3,
        ).conditions.single.values.single,
      );
      expect(re.hasMatch('@a @b'), isFalse);
      expect(re.hasMatch('@a @b @c'), isTrue);
    });

    test('预设不参与序列化，升级不会把它们写进 filterRules', () {
      final config = FilterConfig(
        rules: const [],
        presetRules: [presetOf(FilterPresetIds.antiGoodsReply, true)],
      );
      expect(config.toJson().containsKey('presetRules'), isFalse);
      expect(config.allRules, hasLength(1));
      expect(FilterConfig.fromJson(config.toJson()).presetRules, isEmpty);
    });
  });

  group('清掉中间版本留下的开关规则', () {
    FilterRule legacyReply(int id, FilterCondition condition) => FilterRule(
      id: id,
      targets: const {FilterTarget.reply},
      source: FilterSource.legacy,
      action: FilterAction.remove,
      conditions: [condition],
    );

    test('只删 legacy 来源、条件与旧逻辑逐字一致的那几条', () {
      final config = FilterConfig(
        rules: [
          legacyReply(
            1,
            const FilterCondition(
              field: FilterField.replyContent,
              op: FilterOp.contains,
              values: [FilterMigration.goodsUrlPrefix],
            ),
          ),
          legacyReply(
            2,
            const FilterCondition(
              field: FilterField.replyContent,
              op: FilterOp.matches,
              values: [FilterMigration.atOnlyPattern],
            ),
          ),
          legacyReply(
            3,
            FilterCondition(
              field: FilterField.replyContent,
              op: FilterOp.matches,
              values: [FilterMigration.atCountPattern(3)],
            ),
          ),
          // 用户自己写的同条件规则不能动。
          FilterRule(
            id: 4,
            targets: const {FilterTarget.reply},
            conditions: const [
              FilterCondition(
                field: FilterField.replyContent,
                op: FilterOp.contains,
                values: [FilterMigration.goodsUrlPrefix],
              ),
            ],
          ),
          // 别的旧关键词迁移规则也不能动。
          legacyReply(
            5,
            const FilterCondition(
              field: FilterField.replyContent,
              op: FilterOp.contains,
              values: ['剧透'],
            ),
          ),
        ],
      );
      final out = FilterMigration.dropMigratedToggles(config);
      expect(out.dropped, 3);
      expect(out.changed, isTrue);
      expect(out.config.rules.map((rule) => rule.id), [4, 5]);
    });

    test('没有可清规则时原样返回', () {
      final out = FilterMigration.dropMigratedToggles(FilterConfig.empty);
      expect(out.changed, isFalse);
      expect(out.dropped, 0);
      expect(out.config.rules, isEmpty);
    });
  });
}
