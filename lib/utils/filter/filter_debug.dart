/// 隐藏判定的诊断统计。
///
/// 目的是回答一个具体问题：**有没有因为接口没给字段而大面积漏藏**。
/// 引擎在「规则本该命中、但字段为空」时会记一笔，用户可以据此判断是规则写错
/// 还是数据缺失。默认关闭，只在设置页手动打开；统计只在内存里，不落盘。
library;

import 'package:PiliPlus/utils/filter/filter_rule.dart';

/// 一次判定结果里供诊断使用的信息，由引擎填好后交给 [FilterDebug]。
class FilterDebugHit {
  final String target;
  final String title;
  final String action;
  final String reason;
  final FilterSource? source;
  final String? snippet;

  const FilterDebugHit({
    required this.target,
    required this.title,
    required this.action,
    required this.reason,
    this.source,
    this.snippet,
  });
}

class FilterDebugEntry {
  final DateTime at;
  final String target;
  final String title;
  final String action;
  final String reason;
  final String? snippet;

  /// 这条是「因缺字段而没藏」时，缺的是哪个字段。
  final String? missingField;

  const FilterDebugEntry({
    required this.at,
    required this.target,
    required this.title,
    required this.action,
    required this.reason,
    this.snippet,
    this.missingField,
  });

  bool get isMissing => missingField != null;

  String get line =>
      '${at.toIso8601String()} [$target] $title → $action'
      '${snippet == null ? '' : '「$snippet」'}'
      '${missingField == null ? '' : ' [缺字段:$missingField]'}'
      ' | $reason';
}

class FilterDebugStats {
  /// 参与判定的条目数。
  int judged = 0;

  /// 判定为隐藏的条目数。
  int hidden = 0;

  /// 因字段缺失而可能漏藏的条目数（同一条件只记一次）。
  int missing = 0;

  /// 因字段缺失而漏藏的次数，按字段分组。
  final Map<FilterField, int> missingByField = {};

  /// 命中次数，按来源分组。
  final Map<FilterSource, int> hiddenBySource = {};

  /// 最近若干条诊断记录，界面上按时间倒序显示。
  final List<FilterDebugEntry> recent = [];

  static const recentLimit = 50;

  double get missingRate => judged == 0 ? 0 : missing / judged;

  void reset() {
    judged = 0;
    hidden = 0;
    missing = 0;
    missingByField.clear();
    hiddenBySource.clear();
    recent.clear();
  }
}

abstract final class FilterDebug {
  static bool enabled = false;

  static final FilterDebugStats stats = FilterDebugStats();

  /// 缺字段漏藏占比超过这个比例就值得提醒（默认 30%）。
  static const warnRate = 0.3;

  static void reset() => stats.reset();

  static void recordJudged() {
    if (enabled) stats.judged++;
  }

  static void recordHidden(FilterDebugHit hit) {
    if (!enabled) return;
    stats.hidden++;
    if (hit.source != null) {
      stats.hiddenBySource.update(
        hit.source!,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
    }
    _push(hit);
  }

  static void recordMissing(FilterField field, FilterDebugHit hit) {
    if (!enabled) return;
    stats.missing++;
    stats.missingByField.update(
      field,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    _push(hit, missingField: field);
  }

  static void _push(FilterDebugHit hit, {FilterField? missingField}) {
    stats.recent.insert(
      0,
      FilterDebugEntry(
        at: DateTime.now(),
        target: hit.target,
        title: hit.title,
        action: hit.action,
        reason: hit.reason,
        snippet: hit.snippet,
        missingField: missingField?.label,
      ),
    );
    if (stats.recent.length > FilterDebugStats.recentLimit) {
      stats.recent.removeRange(
        FilterDebugStats.recentLimit,
        stats.recent.length,
      );
    }
  }

  static String report() {
    final buffer = StringBuffer()
      ..writeln('判定 ${stats.judged} 条，隐藏 ${stats.hidden} 条');
    if (stats.judged > 0) {
      final percent = (stats.hidden / stats.judged * 100).toStringAsFixed(1);
      buffer.writeln('隐藏率 $percent%');
    }
    if (stats.missing > 0) {
      buffer.writeln(
        '疑似缺字段漏藏 ${stats.missing} 条'
        '（${(stats.missingRate * 100).toStringAsFixed(1)}%）',
      );
      for (final entry in stats.missingByField.entries) {
        buffer.writeln('  ${entry.key.label}: ${entry.value}');
      }
    }
    if (stats.missingRate > warnRate && stats.judged > 20) {
      buffer.writeln('⚠ 缺字段比例偏高，先确认规则用的字段在当前列表真的取得到');
    }
    return buffer.toString().trimRight();
  }
}
