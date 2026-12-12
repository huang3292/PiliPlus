import 'dart:convert';

import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:flutter_test/flutter_test.dart';

/// 规则页右上角的「导入/导出规则」走的是 `FilterConfig.toJson()` →
/// `showImportExportDialog`（剪贴板/文件）→ `importConfig` → `FilterConfig.fromJson()`。
/// 这里把这条链路里最容易出问题的部分钉住：导出再导入不能丢字段、不能多出
/// 提示类字段、字符串化的文本也要能吃回去。
FilterConfig buildConfig() => const FilterConfig(
  rules: [
    FilterRule(
      id: 7,
      targets: {FilterTarget.reply, FilterTarget.dyn},
      conditions: [
        // nickname 支持评论/视频/动态三种范围，跨范围的规则才不会被校验丢弃
        FilterCondition(
          field: FilterField.nickname,
          op: FilterOp.contains,
          values: ['剧透', '带货'],
          caseSensitive: true,
        ),
        FilterCondition(
          field: FilterField.uidLength,
          op: FilterOp.between,
          values: ['1', '16'],
        ),
      ],
      action: FilterAction.collapse,
      source: FilterSource.legacy,
      videoContexts: {VideoContext.recommend, VideoContext.hot},
      dynamicContexts: {DynamicContext.repost},
      priority: 3,
    ),
    FilterRule(
      id: 9,
      enabled: false,
      targets: {FilterTarget.video},
      conditions: [
        FilterCondition(
          field: FilterField.uid,
          op: FilterOp.equals,
          values: ['1234567890123456'],
        ),
      ],
      source: FilterSource.localBlacklist,
    ),
  ],
  exempts: [
    FilterExempt(id: 11, uid: 42, name: '老朋友', accountMid: 1001),
  ],
  officialBlacklist: [FilterExempt(id: 12, uid: 99, name: '已拉黑')],
  officialAccountMid: 1001,
  display: {
    FilterTarget.reply: FilterAction.collapse,
    FilterTarget.danmaku: FilterAction.remove,
  },
  officialTargets: {FilterTarget.reply, FilterTarget.search},
  localTargets: {FilterTarget.video},
  legacySnapshot: {'replyKeyword': '剧透'},
);

void main() {
  group('导出再导入', () {
    test('完整配置往返后字段一个不少', () {
      final source = buildConfig();
      final json =
          jsonDecode(jsonEncode(source.toJson())) as Map<String, dynamic>;
      final decoded = FilterConfig.fromJson(json);

      expect(decoded.warnings, isEmpty, reason: '自己导出的文件不该解析出警告');
      expect(decoded.rules, hasLength(2));

      final first = decoded.rules[0];
      expect(first.id, 7);
      expect(first.enabled, isTrue);
      expect(first.targets, {FilterTarget.reply, FilterTarget.dyn});
      expect(first.action, FilterAction.collapse);
      expect(first.source, FilterSource.legacy);
      expect(first.priority, 3);
      expect(first.videoContexts, {VideoContext.recommend, VideoContext.hot});
      expect(first.dynamicContexts, {DynamicContext.repost});
      expect(first.conditions, hasLength(2));
      expect(first.conditions[0].values, ['剧透', '带货']);
      expect(first.conditions[0].caseSensitive, isTrue);
      expect(first.conditions[1].op, FilterOp.between);
      expect(first.conditions[1].values, ['1', '16']);

      final second = decoded.rules[1];
      expect(second.enabled, isFalse, reason: '停用的规则不能导出后被启用');
      expect(second.action, isNull, reason: '跟随范围默认要保留为 null');
      expect(second.source, FilterSource.localBlacklist);

      expect(decoded.exempts.single.uid, 42);
      expect(decoded.exempts.single.name, '老朋友');
      expect(decoded.exempts.single.accountMid, 1001);

      expect(decoded.officialBlacklist.single.uid, 99);
      expect(decoded.officialAccountMid, 1001);

      expect(decoded.display[FilterTarget.reply], FilterAction.collapse);
      expect(decoded.display[FilterTarget.danmaku], FilterAction.remove);

      expect(decoded.officialTargets, {
        FilterTarget.reply,
        FilterTarget.search,
      });
      expect(decoded.localTargets, {FilterTarget.video});
      expect(decoded.legacySnapshot, {'replyKeyword': '剧透'});
    });

    test('导出的内容不带解析提示，避免越导越脏', () {
      final json = buildConfig().toJson();
      expect(json.containsKey('warnings'), isFalse);
    });

    test('空配置导出后能原样读回空配置', () {
      final json = FilterConfig.empty.toJson();
      // rules 无条件写（空列表也写），其余可选字段为空时不写。
      expect(json.keys.toList(), ['version', 'rules']);
      expect(json['rules'], isEmpty);
      final decoded = FilterConfig.fromJson(jsonDecode(jsonEncode(json)));
      expect(decoded.rules, isEmpty);
      expect(decoded.exempts, isEmpty);
      expect(decoded.display, isEmpty);
      expect(decoded.warnings, isEmpty);
    });

    test('带缩进换行的剪贴板文本能导入（真实导出格式）', () {
      final pretty = const JsonEncoder.withIndent('    ')
          .convert(buildConfig().toJson());
      expect(pretty.contains('\n'), isTrue);

      final decoded = FilterConfig.tryDecode(pretty);
      expect(decoded.rules, hasLength(2), reason: '格式化后的 JSON 必须照样能读');
      expect(decoded.display[FilterTarget.reply], FilterAction.collapse);
    });

    test('默认作用范围不写进文件，导入时回到默认集合', () {
      final json = buildConfig().toJson();
      final decoded = FilterConfig.fromJson(jsonDecode(jsonEncode(json)));
      // buildConfig 里两组都改过，所以文件里有；这里清掉再验默认值。
      final bare = Map<String, dynamic>.from(json)..remove('officialTargets');
      final fallback = FilterConfig.fromJson(bare);
      expect(fallback.officialTargets, FilterConfig.defaultBlacklistTargets);
      expect(
        decoded.officialTargets,
        isNot(FilterConfig.defaultBlacklistTargets),
      );
    });
  });
}
