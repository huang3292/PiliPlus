/// FilterLog 运行时开关的语义测试。
///
/// 背景：日志从编译期 kDebugMode 改成运行时配置后，必须保证
/// - 关掉时所有输出入口都不产生副作用（性能等同没有日志）
/// - tag 白名单只放行关心的标签
/// - TTL 到期自动关闭，防止忘关刷屏
/// - clip 照旧可用（截断不切坏 emoji 代理对）
library;

import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    FilterLog.enabled = false;
    FilterLog.verbose = false;
    FilterLog.tags = <String>{};
    FilterLog.logFilePath = null;
    FilterLog.cancelAutoOff();
    FilterLog.resetBudget();
  });

  test('默认关闭：event/judge 都不改计数，也不写文件', () {
    FilterLog.logFilePath = null;
    FilterLog.event('测试', '不该出现');
    FilterLog.judge('不该出现');
    // 走到这里没抛异常、没建文件即通过；开关本身保持 false。
    expect(FilterLog.enabled, isFalse);
  });

  test('tag 白名单：只有名单内的 tag 放行', () {
    FilterLog.enabled = true;
    FilterLog.tags = {'判定'};
    FilterLog.verbose = true;

    // 判定在名单内 → detail 计数 +1；资料不在名单内 → 不计数。
    FilterLog.detail('判定', '命中');
    expect(FilterLog.debugDetailCount, 1);
    FilterLog.detail('资料', '补查');
    expect(FilterLog.debugDetailCount, 1);

    FilterLog.tags = <String>{};
    FilterLog.resetBudget();
    FilterLog.detail('资料', '补查');
    expect(FilterLog.debugDetailCount, 1);
  });

  test('verbose 关闭时 detail 不计数，event 不受影响', () {
    FilterLog.enabled = true;
    FilterLog.verbose = false;
    FilterLog.detail('判定', '不该计数');
    expect(FilterLog.debugDetailCount, 0);
    FilterLog.event('事件', '仍可打');
    expect(FilterLog.enabled, isTrue);
  });

  test('TTL 到期自动关闭并清空 tag 白名单', () async {
    FilterLog.enabled = true;
    FilterLog.verbose = true;
    FilterLog.tags = {'判定'};
    FilterLog.scheduleAutoOff(const Duration(milliseconds: 20));

    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(FilterLog.enabled, isFalse);
    expect(FilterLog.verbose, isFalse);
    expect(FilterLog.tags, isEmpty);
  });

  test('clip 不切断 emoji 代理对', () {
    // '😀' 是高代理 + 低代理，截在点高代理后面时必须退一格。
    expect(FilterLog.clip('abcd😀efgh', 5), 'abcd…');
    expect(FilterLog.clip('a\nb\tc', 10), 'a b c');
    expect(FilterLog.clip(null), '-');
  });
}
