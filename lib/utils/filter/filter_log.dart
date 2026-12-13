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
/// ## 开关方式（release/profile 同样可用，不需要重编）
///
/// 默认关闭，性能和没有日志一样。要开时二选一：
/// 1. 本地隐藏页 → 更多 → 判定诊断 → 输出运行日志（即时生效）
/// 2. 往应用外部文件目录写 `filter_log.json`，重启 App 生效：
///    `{"enabled":true,"verbose":false,"tags":["判定","遮罩"],"ttlSeconds":600}`
///    - `tags` 只留关心的标签，空/省略表示全部
///    - `ttlSeconds` 到期自动关闭，避免忘关后一直刷日志
///    - `toFile` 为 true 时同时写一份 `filter_log.txt`，方便 adb pull 回贴
///
/// 走独立的 [filterLogger]，不受全局 logger 在 release 下降到 warning 的影响。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/services/logger.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';

abstract final class FilterLog {
  /// 总开关，关掉后判定结果也不打。
  ///
  /// 默认是 debug 包开、release 包关；配置文件或设置页开关会覆盖默认值。
  static bool enabled = kDebugMode;

  /// 逐条规则的落选原因。一个条目常要过十几条规则，列表滚动时噪音大，
  /// 只看「谁被藏了」时可以关掉。
  static bool verbose = kDebugMode;

  /// tag 白名单：为空表示全部。例如 `{'判定', '遮罩'}`。
  static Set<String> tags = <String>{};

  /// 同时把日志写到这个文件，方便 `adb pull`；写不了不影响控制台。
  static String? logFilePath;

  /// 细节行上限：一屏列表能刷出几千行，冲掉前面的关键日志反而没法看。
  static const int detailLimit = 200;

  /// 配置文件名，放在应用外部文件目录（不需要存储权限）。
  static const configFileName = 'filter_log.json';

  static Timer? _expireTimer;
  static int _details = 0;

  /// 启动时调用一次：读配置文件覆盖默认值。
  ///
  /// 读不到 / 格式不对都静默回退默认值，绝不能因为日志文件把 App 启动搞崩。
  static Future<void> load() async {
    try {
      final dir = await getExternalStorageDirectory();
      if (dir == null) return;
      final file = File('${dir.path}${Platform.pathSeparator}$configFileName');
      if (!file.existsSync()) return;
      final Map<String, dynamic> json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (json.containsKey('enabled')) enabled = json['enabled'] == true;
      if (json.containsKey('verbose')) verbose = json['verbose'] == true;
      final rawTags = json['tags'];
      if (rawTags is List && rawTags.isNotEmpty) {
        tags = rawTags.map((e) => e.toString()).toSet();
      }
      final ttl = json['ttlSeconds'];
      if (enabled && ttl is num && ttl > 0) {
        scheduleAutoOff(Duration(seconds: ttl.toInt()));
      }
      if (json['toFile'] == true) {
        logFilePath = '${dir.path}${Platform.pathSeparator}filter_log.txt';
      }
      event(
        '配置',
        '已加载 $configFileName：enabled=$enabled verbose=$verbose '
            'tags=${tags.isEmpty ? '全部' : tags.join('/')} '
            'ttl=${ttl is num ? '${ttl}s' : '无'}',
      );
    } catch (_) {
      // 日志配置是调试辅助，任何异常都按「没有配置」处理。
    }
  }

  /// 设置页即时开关。也会写回配置文件，让重启后保持。
  static Future<void> setEnabled(bool value, {bool? verbose}) async {
    enabled = value;
    if (verbose != null) FilterLog.verbose = verbose;
    resetBudget();
    if (value) {
      event(
        '配置',
        '已手动开启：verbose=$FilterLog.verbose '
            'tags=${tags.isEmpty ? '全部' : tags.join('/')}',
      );
    }
    try {
      final dir = await getExternalStorageDirectory();
      if (dir == null) return;
      final file = File('${dir.path}${Platform.pathSeparator}$configFileName');
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'enabled': enabled,
          'verbose': FilterLog.verbose,
          'tags': tags.toList(),
          'ttlSeconds': _expireTimer == null ? 0 : 600,
        }),
      );
    } catch (_) {
      // 写不进配置也要能即时生效，大不了重启后回默认。
    }
  }

  /// 取消自动关闭计时（设置页重新打开时调用，测试也用得到）。
  static void cancelAutoOff() {
    _expireTimer?.cancel();
    _expireTimer = null;
  }

  /// 当前已打的细节行数，供诊断页显示和测试断言。
  static int get debugDetailCount => _details;

  /// 定时自动关闭，防止忘关后一直刷日志。
  static void scheduleAutoOff(Duration ttl) {
    _expireTimer?.cancel();
    _expireTimer = Timer(ttl, () {
      event('配置', '已到 ${ttl.inSeconds}s，自动关闭运行日志');
      enabled = false;
      verbose = false;
      tags = <String>{};
      _expireTimer = null;
    });
  }

  /// 低频事件：规则加载、资料补查、名单同步。
  static void event(String tag, String message) {
    _write(tag, message);
  }

  /// 高频细节：逐条判定、逐条规则的落选原因。超过 [detailLimit] 自动闭嘴。
  static void detail(String tag, String message) {
    if (!enabled || !verbose) return;
    if (!_accept(tag)) return;
    if (_details > detailLimit) return;
    _details++;
    if (_details == detailLimit + 1) {
      _write(tag, '细节日志已到 $detailLimit 条上限，之后只打判定结果');
      return;
    }
    _write(tag, message);
  }

  /// 判定结论统一走这里，方便一眼从一堆日志里挑出来。
  ///
  /// 卡片会因为父级 setState 重建，同一条判定在短时间内会算很多次；
  /// 内容完全相同的行在 [dedupeWindow] 内只留一次，滚动时才不会被刷屏。
  static void judge(String message) {
    if (!enabled) return;
    if (!_accept('判定')) return;
    final now = DateTime.now();
    final last = _seen[message];
    if (last != null && now.difference(last) < dedupeWindow) return;
    if (_seen.length > 500) _seen.clear();
    _seen[message] = now;
    _write('判定', message);
  }

  /// 同一条判定多久之内算重复。
  static const dedupeWindow = Duration(seconds: 2);

  static final Map<String, DateTime> _seen = {};

  static bool _accept(String tag) => tags.isEmpty || tags.contains(tag);

  static void _write(String tag, String message) {
    if (!enabled) return;
    if (!_accept(tag)) return;
    filterLogger.d('🛡 $tag · $message');
    final file = logFilePath;
    if (file == null) return;
    try {
      File(file).writeAsString(
        '${DateTime.now().toIso8601String()} 🛡 $tag · $message\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // 写文件失败就只用控制台，不影响过滤逻辑。
    }
  }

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
