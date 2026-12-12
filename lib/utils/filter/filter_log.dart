/// 过滤链路的运行日志：每次判定都往控制台打一行，回答「这条为什么被藏 /
/// 为什么没藏」。
///
/// 排查顺序：
/// - 看到 `→ 放行` 且后面跟着「落选：…」，说明规则没匹配上，括号里就是原因
///   （场景不符 / 缺字段 / 条件不成立），能直接对上设置页里的规则号
/// - 看到 `→ 占位遮罩 / 折叠成一行 / 完全隐藏`，说明命中了，后面的规则号、
///   来源、片段就是命中的依据
/// - 一条日志都没有，通常是这一页还没接过滤（或 [FilterLog.enabled] 被关掉）
///
/// 默认只在 debug 构建输出：release 下 [logger] 自身级别是 warning，
/// 这些 trace 不会带到线上，也不会写进日志文件。
library;

import 'package:PiliPlus/services/logger.dart';
import 'package:flutter/foundation.dart';

abstract final class FilterLog {
  /// 总开关，关掉后判定结果也不打。
  static bool enabled = kDebugMode;

  /// 逐条规则的落选原因。一个条目常要过十几条规则，列表滚动时噪音大，
  /// 只看「谁被藏了」时可以关掉。
  static bool verbose = kDebugMode;

  /// 细节行上限：一屏列表能刷出几千行，冲掉前面的关键日志反而没法看。
  static const int detailLimit = 200;

  static int _details = 0;

  /// 低频事件：规则加载、资料补查、名单同步。
  static void event(String tag, String message) {
    if (!enabled) return;
    logger.d('🛡 $tag · $message');
  }

  /// 高频细节：逐条判定、逐条规则的落选原因。超过 [detailLimit] 自动闭嘴。
  static void detail(String tag, String message) {
    if (!enabled || !verbose) return;
    if (_details > detailLimit) return;
    _details++;
    if (_details == detailLimit + 1) {
      logger.d('🛡 $tag · 细节日志已到 $detailLimit 条上限，之后只打判定结果');
      return;
    }
    logger.d('🛡 $tag · $message');
  }

  /// 判定结论统一走这里，方便一眼从一堆日志里挑出来。
  ///
  /// 卡片会因为父级 setState 重建，同一条判定在短时间内会算很多次；
  /// 内容完全相同的行在 [dedupeWindow] 内只留一次，滚动时才不会被刷屏。
  static void judge(String message) {
    if (!enabled) return;
    final now = DateTime.now();
    final last = _seen[message];
    if (last != null && now.difference(last) < dedupeWindow) return;
    if (_seen.length > 500) _seen.clear();
    _seen[message] = now;
    logger.d('🛡 判定 · $message');
  }

  /// 同一条判定多久之内算重复。
  static const dedupeWindow = Duration(seconds: 2);

  static final Map<String, DateTime> _seen = {};

  /// 重新计数，供「诊断」页手动清空后继续观察。
  static void resetBudget() {
    _details = 0;
    _seen.clear();
  }

  /// 单行截断。标题、评论里带换行的不少，整段打出来会把一条日志拆成好几行，
  /// 用控制台过滤时反而找不到。
  ///
  /// 截断点要避开代理对：标题里 emoji 很常见，切在代理对中间会打出半个字符，
  /// 控制台显示成乱码，也没法按片段搜索。
  static String clip(Object? value, [int max = 48]) {
    if (value == null) return '-';
    final text = value.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return '-';
    if (text.length <= max) return text;
    var end = max;
    if (end > 0 && _isHighSurrogate(text.codeUnitAt(end - 1))) {
      end -= 1;
    }
    return '${text.substring(0, end)}…';
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
}
