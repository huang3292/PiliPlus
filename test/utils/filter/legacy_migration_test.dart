import 'package:PiliPlus/utils/filter/filter_migration.dart';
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

  group('旧评论开关迁移', () {
    test('三个开关各生成一条直接隐藏的规则', () {
      final result = FilterMigration.mergeLegacyToggles(FilterConfig.empty, {
        'antiGoodsReply': '1',
        'blockAtOnlyReply': '1',
        'blockReplyAtCount': '3',
      });
      expect(result.changed, isTrue);
      expect(result.config.rules, hasLength(3));
      for (final rule in result.config.rules) {
        expect(rule.targets.single, FilterTarget.reply);
        expect(rule.source, FilterSource.legacy);
        // 旧开关本来就是「不显示」，不能跟着评论默认的折叠走。
        expect(rule.action, FilterAction.remove);
        expect(rule.conditions.single.field, FilterField.replyContent);
      }
      expect(result.config.warnings, isNotEmpty);
    });

    test('只含 @ 的正则认得子评论前缀，不误伤正常评论', () {
      final result = FilterMigration.mergeLegacyToggles(FilterConfig.empty, {
        'blockAtOnlyReply': '1',
      });
      final re = RegExp(
        result.config.rules.single.conditions.single.values.single,
      );
      expect(re.hasMatch('@张三 @李四'), isTrue);
      expect(re.hasMatch('  @张三  '), isTrue);
      expect(re.hasMatch('回复 @张三 : @李四'), isTrue);
      expect(re.hasMatch('@张三 说得对'), isFalse);
      expect(re.hasMatch('看这个'), isFalse);
    });

    test('@ 数量按阈值生成，少于阈值不命中', () {
      final result = FilterMigration.mergeLegacyToggles(FilterConfig.empty, {
        'blockReplyAtCount': '3',
      });
      final re = RegExp(
        result.config.rules.single.conditions.single.values.single,
      );
      expect(re.hasMatch('@a @b'), isFalse);
      expect(re.hasMatch('@a @b @c'), isTrue);
    });

    test('同一个开关不会重复迁移', () {
      const values = {'antiGoodsReply': '1'};
      final first = FilterMigration.mergeLegacyToggles(
        FilterConfig.empty,
        values,
      );
      final second = FilterMigration.mergeLegacyToggles(first.config, values);
      expect(second.changed, isFalse);
      expect(second.config.rules, hasLength(1));
    });

    test('关掉开关不删已迁出来的规则，只留一句说明', () {
      final first = FilterMigration.mergeLegacyToggles(FilterConfig.empty, {
        'antiGoodsReply': '1',
      });
      final second = FilterMigration.mergeLegacyToggles(first.config, {
        'antiGoodsReply': '0',
      });
      expect(second.changed, isTrue);
      expect(second.config.rules, hasLength(1));
      expect(
        second.config.warnings.any((note) => note.contains('已关闭')),
        isTrue,
      );
    });

    test('从没设置过的开关不产生规则也不写快照', () {
      final result = FilterMigration.mergeLegacyToggles(FilterConfig.empty, {});
      expect(result.changed, isFalse);
      expect(result.config.rules, isEmpty);
      expect(result.config.legacySnapshot, isEmpty);
    });
  });
}
