import 'dart:async';

import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/filter/author_profile.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:PiliPlus/utils/filter/filter_marks.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:PiliPlus/utils/global_data.dart';

/// 数据层唯一该问的地方：把「结构化规则、B 站黑名单」收敛成一次判定，
/// 并把结果交给渲染层。
abstract final class FilterJudge {
  static int? _accountMid;

  /// 账号变化后旧账号的评论标记和官方黑名单结论都不能继续用。
  static bool ensureAccount() {
    final mid = Accounts.main.mid;
    if (_accountMid == mid) return false;
    _accountMid = mid;
    FilterMarks.clear();
    AuthorProfileCache.clear();
    scheduleMicrotask(() => FilterStore.revision.value++);
    return true;
  }

  static FilterDecision decide({
    required FilterTarget target,
    required FilterSubject subject,
    VideoContext videoContext = VideoContext.other,
    DynamicContext dynamicContext = DynamicContext.main,
  }) => decideAny(
    target: target,
    subjects: [subject],
    videoContext: videoContext,
    dynamicContext: dynamicContext,
  );

  static FilterDecision decideAny({
    required FilterTarget target,
    required Iterable<FilterSubject> subjects,
    VideoContext videoContext = VideoContext.other,
    DynamicContext dynamicContext = DynamicContext.main,
  }) {
    ensureAccount();
    final list = subjects.toList(growable: false);
    if (!FilterStore.engine.hasActiveRules &&
        !list.any((subject) => blacklisted(subject.uid))) {
      // 整条链路被跳过。这里必须留一句话，否则没有日志会被误判成
      // 「过滤没接上」，而不是「确实没有规则需要跑」。
      FilterLog.detail(
        '跳过',
        '${target.label} 没有启用规则、也不在任何名单里，未进入判定',
      );
      return const FilterDecision.pass();
    }
    return FilterStore.engine.decideAny(
      target: target,
      subjects: list,
      isBlacklisted: (subject) => blacklisted(subject.uid),
      useOfficialBlacklist: _officialMirrorActive,
      accountMid: Accounts.main.mid,
      videoContext: videoContext,
      dynamicContext: dynamicContext,
    );
  }

  static bool get _officialMirrorActive {
    final accountMid = FilterStore.config.officialAccountMid;
    return accountMid != null && accountMid == Accounts.main.mid;
  }

  /// 旧版本地黑名单缓存没有账号归属，继续按应用级本地名单兼容；
  /// 服务端官方名单只走带 officialAccountMid 的镜像，不再写进这个缓存。
  static bool blacklisted(int? uid) =>
      uid != null && uid > 0 && GlobalData().blackMids.contains(uid);
}
