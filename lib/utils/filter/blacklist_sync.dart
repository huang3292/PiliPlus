import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';

enum BlacklistSyncDirection {
  bToLocal('加入本地'),
  localToB('推送 B 站');

  const BlacklistSyncDirection(this.label);

  final String label;
}

enum BlacklistSyncMode {
  bToLocal('B 站 → 本地'),
  localToB('本地 → B 站'),
  bidirectional('双向');

  const BlacklistSyncMode(this.label);

  final String label;

  bool get includesBToLocal =>
      this == BlacklistSyncMode.bToLocal ||
      this == BlacklistSyncMode.bidirectional;

  bool get includesLocalToB =>
      this == BlacklistSyncMode.localToB ||
      this == BlacklistSyncMode.bidirectional;
}

class BlacklistSyncEntry {
  final int uid;
  final String name;

  const BlacklistSyncEntry({required this.uid, this.name = ''});

  String get label => name.isEmpty ? 'UID $uid' : '$name（UID $uid）';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BlacklistSyncEntry && other.uid == uid && other.name == name;

  @override
  int get hashCode => Object.hash(uid, name);
}

class BlacklistSyncPlan {
  final List<BlacklistSyncEntry> toLocal;
  final List<BlacklistSyncEntry> toRemote;
  final List<BlacklistSyncEntry> conflicts;

  const BlacklistSyncPlan({
    this.toLocal = const [],
    this.toRemote = const [],
    this.conflicts = const [],
  });

  bool get isEmpty => toLocal.isEmpty && toRemote.isEmpty;

  factory BlacklistSyncPlan.diff({
    required Map<int, String> remote,
    required Iterable<int> officialUids,
    required Iterable<FilterRule> localRules,
    required Iterable<int> exemptUids,
    required BlacklistSyncMode mode,
  }) {
    final remoteEntries = _normalize(remote);
    final official = officialUids.where((uid) => uid > 0).toSet();
    final exempts = exemptUids.where((uid) => uid > 0).toSet();
    final local = _localEntries(localRules);

    final toLocal = mode.includesBToLocal
        ? remoteEntries.values
              .where((entry) => !official.contains(entry.uid))
              .toList()
        : <BlacklistSyncEntry>[];
    final toRemote = mode.includesLocalToB
        ? local.values
              .where(
                (entry) =>
                    !remoteEntries.containsKey(entry.uid) &&
                    !exempts.contains(entry.uid),
              )
              .toList()
        : <BlacklistSyncEntry>[];

    final conflicts = <int, BlacklistSyncEntry>{};
    if (mode.includesBToLocal) {
      for (final entry in remoteEntries.values) {
        if (exempts.contains(entry.uid)) conflicts[entry.uid] = entry;
      }
    }
    if (mode.includesLocalToB) {
      for (final entry in local.values) {
        if (exempts.contains(entry.uid)) conflicts[entry.uid] = entry;
      }
    }

    return BlacklistSyncPlan(
      toLocal: _sorted(toLocal),
      toRemote: _sorted(toRemote),
      conflicts: _sorted(conflicts.values),
    );
  }
}

class BlacklistSyncFailure {
  final BlacklistSyncEntry entry;
  final BlacklistSyncDirection direction;
  final String message;

  const BlacklistSyncFailure({
    required this.entry,
    required this.direction,
    required this.message,
  });
}

class BlacklistSyncResult {
  final List<BlacklistSyncEntry> addedToLocal;
  final List<BlacklistSyncEntry> pushedToB;
  final List<BlacklistSyncFailure> failures;
  final bool cancelled;

  const BlacklistSyncResult({
    this.addedToLocal = const [],
    this.pushedToB = const [],
    this.failures = const [],
    this.cancelled = false,
  });

  bool get succeeded => failures.isEmpty && !cancelled;
}

typedef RemoteBlacklistApplier =
    Future<void> Function(List<BlacklistSyncEntry> entries);
typedef RemoteBlacklistPusher =
    Future<String?> Function(BlacklistSyncEntry entry);

Future<BlacklistSyncResult> runBlacklistSync({
  required BlacklistSyncPlan plan,
  required RemoteBlacklistApplier applyRemote,
  required RemoteBlacklistPusher pushRemote,
  bool Function()? isCancelled,
  bool Function(String message)? isFatalError,
  void Function(int completed, int total)? onProgress,
}) async {
  final local = List<BlacklistSyncEntry>.unmodifiable(plan.toLocal);
  final remote = List<BlacklistSyncEntry>.unmodifiable(plan.toRemote);
  final addedToLocal = <BlacklistSyncEntry>[];
  final pushedToB = <BlacklistSyncEntry>[];
  final failures = <BlacklistSyncFailure>[];
  final total = local.length + remote.length;
  var completed = 0;
  var cancelled = false;

  void report() => onProgress?.call(completed, total);
  bool stopped() => isCancelled?.call() ?? false;

  report();
  FilterLog.event(
    '同步',
    '开始：B 站→本地 ${local.length} 条，本地→B 站 ${remote.length} 条',
  );
  if (local.isNotEmpty && !stopped()) {
    try {
      await applyRemote(local);
      addedToLocal.addAll(local);
      FilterLog.event('同步', 'B 站→本地 写入 ${local.length} 条');
    } on Object catch (error) {
      FilterLog.event('同步', 'B 站→本地 整批失败：$error');
      failures.addAll(
        local.map(
          (entry) => BlacklistSyncFailure(
            entry: entry,
            direction: BlacklistSyncDirection.bToLocal,
            message: error.toString(),
          ),
        ),
      );
    }
    completed += local.length;
    report();
  }

  for (final entry in remote) {
    if (stopped()) {
      cancelled = true;
      break;
    }
    String? message;
    try {
      message = await pushRemote(entry);
    } on Object catch (error) {
      message = error.toString();
    }
    if (message == null) {
      pushedToB.add(entry);
    } else {
      // 单条失败最常见的原因是对方关了自己可见的黑名单 / 已注销，
      // 逐条打出来才知道卡在谁身上。
      FilterLog.detail('同步', 'uid=${entry.uid} 推送失败：$message');
      failures.add(
        BlacklistSyncFailure(
          entry: entry,
          direction: BlacklistSyncDirection.localToB,
          message: message,
        ),
      );
    }
    completed++;
    report();
    if (message != null && (isFatalError?.call(message) ?? false)) break;
  }

  if (!cancelled && stopped()) cancelled = true;
  FilterLog.event(
    '同步',
    '结束：写入本地 ${addedToLocal.length} 条，推送到 B 站 ${pushedToB.length} 条，'
        '失败 ${failures.length} 条${cancelled ? '，中途取消' : ''}',
  );
  return BlacklistSyncResult(
    addedToLocal: List.unmodifiable(addedToLocal),
    pushedToB: List.unmodifiable(pushedToB),
    failures: List.unmodifiable(failures),
    cancelled: cancelled,
  );
}

int? localUidForSync(FilterRule rule) {
  if (!rule.enabled ||
      rule.source != FilterSource.local ||
      rule.conditions.length != 1) {
    return null;
  }
  final condition = rule.conditions.single;
  if (condition.field != FilterField.uid || condition.op != FilterOp.equals) {
    return null;
  }
  if (condition.values.length != 1) return null;
  final uid = int.tryParse(condition.values.single);
  return uid != null && uid > 0 ? uid : null;
}

/// B 站名单是「UID → 昵称」，统一转成条目对象；调用方后面要用 uid 做集合判断、
/// 要拿 name 做预览，直接拿字符串会编译不过（历史遗留的空实现）。
Map<int, BlacklistSyncEntry> _normalize(Map<int, String> entries) {
  final result = <int, BlacklistSyncEntry>{};
  for (final entry in entries.entries) {
    if (entry.key <= 0) continue;
    result.putIfAbsent(
      entry.key,
      () => BlacklistSyncEntry(uid: entry.key, name: entry.value.trim()),
    );
  }
  return result;
}

Map<int, BlacklistSyncEntry> _localEntries(Iterable<FilterRule> rules) {
  final result = <int, BlacklistSyncEntry>{};
  for (final rule in rules) {
    final uid = localUidForSync(rule);
    if (uid != null) {
      result.putIfAbsent(uid, () => BlacklistSyncEntry(uid: uid));
    }
  }
  return result;
}

List<BlacklistSyncEntry> _sorted(Iterable<BlacklistSyncEntry> entries) =>
    entries.toList()..sort((a, b) => a.uid.compareTo(b.uid));
