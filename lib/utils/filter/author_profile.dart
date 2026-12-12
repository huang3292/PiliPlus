/// 视频列表里没有等级、认证、会员信息，需要按 mid 额外查一次名片接口。
///
/// 策略是「按需 + 缓存」：只有规则真的用到这些字段才发请求；同一个 UP 只查
/// 一次，失败也不重试风暴；并发上限 4，避免一页 20 个作者同时打爆接口。
/// 查到新资料后 [revision] +1，卡片据此重算，不需要整页刷新。
library;

import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:flutter/foundation.dart';

class AuthorProfile {
  final int? level;
  final int? officialType;
  final int? vipType;
  final int? vipStatus;

  const AuthorProfile({
    this.level,
    this.officialType,
    this.vipType,
    this.vipStatus,
  });
}

abstract final class AuthorProfileCache {
  static final Map<int, AuthorProfile> _profiles = {};

  /// 查过但没有资料（账号不存在、接口拒绝）。不再重试，避免每次滚动都打请求。
  static final Set<int> _missing = {};

  /// 失败次数：接口偶发失败只重试一次，之后按「查不到」处理。
  static final Map<int, int> _attempts = {};

  static final Set<int> _pending = {};
  static final List<int> _queue = [];
  static int _running = 0;
  static const _maxConcurrent = 4;

  /// 资料更新后通知卡片重算。
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static AuthorProfile? of(int? uid) {
    if (uid == null || uid <= 0) return null;
    return _profiles[uid];
  }

  /// 现有规则里是否有针对视频的等级/认证/会员条件；没有就完全不发请求。
  static bool get needed {
    for (final rule in FilterStore.config.rules) {
      if (!rule.enabled || !rule.targets.contains(FilterTarget.video)) continue;
      for (final condition in rule.conditions) {
        final field = condition.field;
        if (field == FilterField.level ||
            field == FilterField.official ||
            field == FilterField.vipType ||
            field == FilterField.vipEffective) {
          return true;
        }
      }
    }
    return false;
  }

  /// 把缺资料的 mid 排队。可以随时调用，重复调用不会重复请求。
  static void ensure(Iterable<int?> uids) {
    if (!needed) {
      // 没有规则用这些字段时一条请求都不发，日志里说明一下，
      // 免得看到「等级条件不生效」以为是接口问题。
      FilterLog.detail('资料', '当前规则没用到等级/认证/会员字段，不发名片请求');
      return;
    }
    var queued = 0;
    for (final uid in uids) {
      if (uid == null || uid <= 0) continue;
      if (_profiles.containsKey(uid) ||
          _missing.contains(uid) ||
          _pending.contains(uid)) {
        continue;
      }
      _pending.add(uid);
      _queue.add(uid);
      queued++;
    }
    if (queued > 0) {
      FilterLog.event('资料', '规则要用等级/会员字段，排队补查 $queued 个作者名片');
      _pump();
    }
  }

  static void _pump() {
    while (_running < _maxConcurrent && _queue.isNotEmpty) {
      final uid = _queue.removeAt(0);
      _running++;
      _fetch(uid).whenComplete(() {
        _running--;
        _pending.remove(uid);
        _pump();
      });
    }
  }

  static Future<void> _fetch(int uid) async {
    try {
      final res = await MemberHttp.memberCardInfo(mid: uid);
      final data = res.dataOrNull;
      final card = data?.card;
      if (card == null) {
        _gaveUp(uid);
        return;
      }
      _profiles[uid] = AuthorProfile(
        level: card.level,
        officialType: card.official?.type,
        vipType: card.vip?.type,
        vipStatus: card.vip?.status,
      );
      FilterLog.event(
        '资料',
        'uid=$uid 名片到达 lv=${card.level ?? '-'} '
            '认证=${card.official?.type ?? '-'} '
            '会员=${card.vip?.type ?? '-'}/${card.vip?.status ?? '-'}',
      );
      _scheduleBump();
    } on Object {
      _gaveUp(uid);
    }
  }

  static void _gaveUp(int uid) {
    final attempts = (_attempts[uid] ?? 0) + 1;
    _attempts[uid] = attempts;
    if (attempts >= 2) {
      _missing.add(uid);
      FilterLog.event(
        '资料',
        'uid=$uid 连续 $attempts 次没取到名片，标记为查不到；'
            '依赖等级/会员的规则对它会一直按放行处理',
      );
    } else {
      FilterLog.event('资料', 'uid=$uid 取名片失败（第 $attempts 次），下次还会再试');
    }
  }

  /// 一页通常有十几个作者，合并成一次刷新，避免逐条重建列表。
  static bool _bumpScheduled = false;

  static void _scheduleBump() {
    if (_bumpScheduled) return;
    _bumpScheduled = true;
    Future<void>.delayed(const Duration(milliseconds: 120), () {
      _bumpScheduled = false;
      revision.value++;
      FilterStore.revision.value++;
    });
  }

  /// 账号切换或规则清空时清掉缓存，避免串号。
  static void clear() {
    _profiles.clear();
    _missing.clear();
    _attempts.clear();
    _queue.clear();
    _pending.clear();
    _running = 0;
    revision.value++;
  }
}
