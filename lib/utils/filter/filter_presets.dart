/// 作者原有分散隐藏项 → 内置预设规则。
///
/// 这些规则**不在 filterRules 里落盘**，而是代码内置；用户的开关状态存在
/// 独立 key（[stateKey]）里。这样升级旧版时：
/// - 旧开关开着/阈值非 0 → 对应预设默认启用，条件用用户的旧阈值
/// - 没设置过 → 预设仍显示（用作者设置项的默认档），但默认关闭
/// - 之后用户改的开关状态不会被迁移逻辑覆盖（只在首次升级时读旧值）
///
/// 预设只可禁用、不可删除/编辑，UI 上由 FilterSource.preset 决定。
/// 动作一律 remove：保持作者原来的行为（那些条目原本直接不进列表/被丢掉）。
library;

import 'package:PiliPlus/utils/filter/filter_migration.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';

/// 预设规则的 ID 段。用负数避免和用户规则、黑名单 mirror 的正数 ID 冲突。
abstract final class FilterPresetIds {
  static const antiGoodsReply = -101;
  static const atOnlyReply = -102;
  static const atCountReply = -103;
  static const introReply = -104;
  static const goodsDyn = -201;
  static const likeRatioVideo = -401;
  static const playVideo = -402;
  static const durationVideo = -403;
}

/// 一条预设规则的定义。
class FilterPreset {
  final int id;
  final String label;
  final Set<FilterTarget> targets;

  /// 生效场景。视频质量阈值只在首页推荐/热门/相关视频里生效，
  /// 和作者原来的三档过滤范围一致；不填表示该范围的全部场景。
  final Set<VideoContext>? videoContexts;
  final Set<DynamicContext>? dynamicContexts;

  /// 旧设置 key。首次升级时读它决定默认启用状态。
  final String legacyKey;

  /// 旧值的取值函数。开关类返回 bool，阈值类返回数值字符串。
  final Object? Function(Object? legacyValue) valueOf;

  /// 按取值造条件。取值无效时用 [defaultValue] 造一条默认条件，
  /// 保证预设始终可见，只是默认关闭。
  final FilterCondition Function(Object? value) condition;

  /// 旧值未设置时的默认条件取值（作者设置项的第一档非 0 值）。
  final Object defaultValue;

  const FilterPreset({
    required this.id,
    required this.label,
    required this.targets,
    required this.legacyKey,
    required this.valueOf,
    required this.condition,
    required this.defaultValue,
    this.videoContexts,
    this.dynamicContexts,
  });
}

abstract final class FilterPresets {
  /// 预设开关状态的存储 key：值为 {id: bool} 的 JSON。
  static const stateKey = 'filterPresetStates';

  /// 版本 key：标记旧开关已经读过一次，之后不再覆盖用户自己的修改。
  static const migratedKey = 'filterPresetsMigrated';

  static final all = <FilterPreset>[
    FilterPreset(
      id: FilterPresetIds.antiGoodsReply,
      label: '屏蔽带货评论',
      targets: {FilterTarget.reply},
      legacyKey: 'antiGoodsReply',
      valueOf: (v) => _truthy(v),
      defaultValue: true,
      condition: (_) => const FilterCondition(
        field: FilterField.replyIsGoods,
        op: FilterOp.equals,
        values: ['1'],
      ),
    ),
    FilterPreset(
      id: FilterPresetIds.atOnlyReply,
      label: '屏蔽只包含@的评论',
      targets: {FilterTarget.reply},
      legacyKey: 'blockAtOnlyReply',
      valueOf: (v) => _truthy(v),
      defaultValue: true,
      condition: (_) => const FilterCondition(
        field: FilterField.replyContent,
        op: FilterOp.matches,
        values: [FilterMigration.atOnlyPattern],
      ),
    ),
    FilterPreset(
      id: FilterPresetIds.atCountReply,
      label: '屏蔽@数量过多的评论',
      targets: {FilterTarget.reply},
      legacyKey: 'blockReplyAtCount',
      valueOf: (v) => _intOf(v),
      defaultValue: 3,
      condition: (v) => FilterCondition(
        field: FilterField.replyContent,
        op: FilterOp.matches,
        values: [FilterMigration.atCountPattern(_asInt(v) ?? 3)],
      ),
    ),
    FilterPreset(
      id: FilterPresetIds.introReply,
      label: '屏蔽复制简介评论',
      targets: {FilterTarget.reply},
      legacyKey: 'filterIntro',
      valueOf: (v) => _truthy(v),
      defaultValue: true,
      condition: (_) => const FilterCondition(
        field: FilterField.replyEqualsIntro,
        op: FilterOp.equals,
        values: ['1'],
      ),
    ),
    FilterPreset(
      id: FilterPresetIds.goodsDyn,
      label: '屏蔽带货动态',
      targets: {FilterTarget.dyn},
      // 旧实现只在动态流解析时丢条目，详情页照常展示，这里保持同一范围。
      dynamicContexts: const {DynamicContext.main},
      legacyKey: 'antiGoodsDyn',
      valueOf: (v) => _truthy(v),
      defaultValue: true,
      condition: (_) => const FilterCondition(
        field: FilterField.dynIsGoods,
        op: FilterOp.equals,
        values: ['1'],
      ),
    ),
    // 视频阈值：旧值为 0/未设时启用关闭，条件用作者设置项的第一档非 0 值。
    FilterPreset(
      id: FilterPresetIds.likeRatioVideo,
      label: '低点赞率视频',
      targets: {FilterTarget.video},
      videoContexts: _qualityContexts,
      legacyKey: 'minLikeRatioForRecommend',
      valueOf: (v) => _intOf(v),
      defaultValue: 1,
      condition: (v) => FilterCondition(
        field: FilterField.videoLikeRatio,
        op: FilterOp.lt,
        values: ['${_asInt(v) ?? 1}'],
      ),
    ),
    FilterPreset(
      id: FilterPresetIds.playVideo,
      label: '低播放量视频',
      targets: {FilterTarget.video},
      videoContexts: _qualityContexts,
      legacyKey: 'minPlayForRcmd',
      valueOf: (v) => _intOf(v),
      defaultValue: 50,
      condition: (v) => FilterCondition(
        field: FilterField.videoView,
        op: FilterOp.lt,
        values: ['${_asInt(v) ?? 50}'],
      ),
    ),
    FilterPreset(
      id: FilterPresetIds.durationVideo,
      label: '短视频',
      targets: {FilterTarget.video},
      videoContexts: _qualityContexts,
      legacyKey: 'minDurationForRcmd',
      valueOf: (v) => _intOf(v),
      defaultValue: 30,
      condition: (v) => FilterCondition(
        field: FilterField.videoDuration,
        op: FilterOp.lt,
        values: ['${_asInt(v) ?? 30}'],
      ),
    ),
  ];

  /// 作者原来的质量过滤只跑在首页推荐、热门/排行、相关视频三处
  /// （详情页相关视频还受「过滤器也应用于相关视频」开关控制）。
  /// 限定场景是为了不让会员页、收藏夹这类列表突然开始丢视频。
  static const _qualityContexts = {
    VideoContext.recommend,
    VideoContext.hot,
    VideoContext.related,
  };

  static Object _truthy(Object? value) => switch (value) {
    final bool v => v,
    final int v => v != 0,
    final num v => v != 0,
    final String v => v == '1' || v.toLowerCase() == 'true',
    _ => false,
  };

  static Object? _intOf(Object? value) => switch (value) {
    final int v => v,
    final num v => v.toInt(),
    final String v => int.tryParse(v.trim()),
    _ => null,
  };

  static int? _asInt(Object? value) => switch (value) {
    final int v => v,
    final num v => v.toInt(),
    final String v => int.tryParse(v.trim()),
    _ => null,
  };

  /// 旧值是否表示「用户开过这个功能」。开关看 true，阈值看 > 0。
  static bool wasEnabled(FilterPreset preset, Object? legacyValue) {
    final value = preset.valueOf(legacyValue);
    return switch (value) {
      final bool v => v,
      final int v => v > 0,
      final num v => v > 0,
      _ => false,
    };
  }

  /// 造出预设规则。condition 永远非空（旧值无效时用默认档），
  /// [enabled] 由状态表或旧值决定。
  static FilterRule ruleFor(
    FilterPreset preset, {
    required Object? legacyValue,
    required bool enabled,
  }) {
    final value = preset.valueOf(legacyValue);
    final effective = switch (value) {
      // 开关类预设的条件是固定的（命中即隐藏），旧值只决定「开没开」；
      // 阈值类预设则沿用用户原来的档位，没设过才落到默认档。
      final bool _ => preset.defaultValue,
      final int v when v > 0 => v,
      final num v when v > 0 => v.toInt(),
      _ => preset.defaultValue,
    };
    return FilterRule(
      id: preset.id,
      enabled: enabled,
      targets: preset.targets,
      conditions: [preset.condition(effective)],
      action: FilterAction.remove,
      source: FilterSource.preset,
    );
  }
}
