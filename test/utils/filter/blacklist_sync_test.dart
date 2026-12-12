import 'package:PiliPlus/utils/filter/blacklist_sync.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:flutter_test/flutter_test.dart';

FilterRule uidRule(
  int uid, {
  int id = 1,
  FilterSource source = FilterSource.local,
  bool enabled = true,
  FilterOp op = FilterOp.equals,
  List<FilterCondition>? conditions,
}) => FilterRule(
  id: id,
  enabled: enabled,
  targets: const {FilterTarget.reply},
  source: source,
  conditions:
      conditions ??
      [
        FilterCondition(
          field: FilterField.uid,
          op: op,
          values: ['$uid'],
        ),
      ],
);

void main() {
  group('黑名单同步差异', () {
    test('B → 本地只新增官方镜像，不推送本地规则也不删除旧镜像', () {
      final plan = BlacklistSyncPlan.diff(
        remote: const {1: '甲', 2: '乙', 3: '丙'},
        officialUids: const {1, 99},
        localRules: [uidRule(4)],
        exemptUids: const {2},
        mode: BlacklistSyncMode.bToLocal,
      );

      expect(plan.toLocal.map((entry) => entry.uid), [2, 3]);
      expect(plan.toRemote, isEmpty);
      expect(plan.conflicts.map((entry) => entry.uid), [2]);
    });

    test('本地 → B 站只推送已启用的单条件明确 UID 规则', () {
      final plan = BlacklistSyncPlan.diff(
        remote: const {10: '已在 B 站'},
        officialUids: const {18},
        localRules: [
          uidRule(10, id: 1),
          uidRule(11, id: 2, enabled: false),
          uidRule(12, id: 3),
          uidRule(12, id: 4),
          uidRule(13, id: 5, source: FilterSource.manual),
          uidRule(
            14,
            id: 6,
            conditions: [
              FilterCondition(
                field: FilterField.uidSet,
                op: FilterOp.inList,
                values: const ['14', '15'],
              ),
            ],
          ),
          uidRule(
            16,
            id: 7,
            conditions: [
              FilterCondition(
                field: FilterField.uid,
                op: FilterOp.equals,
                values: const ['16'],
              ),
              FilterCondition(
                field: FilterField.nickname,
                op: FilterOp.equals,
                values: const ['某人'],
              ),
            ],
          ),
          uidRule(17, id: 8),
          uidRule(19, id: 9, op: FilterOp.notEquals),
        ],
        exemptUids: const {17},
        mode: BlacklistSyncMode.localToB,
      );

      expect(plan.toLocal, isEmpty);
      expect(plan.toRemote.map((entry) => entry.uid), [12]);
      expect(plan.conflicts.map((entry) => entry.uid), [17]);
    });

    test('双向同时计算两个方向，白名单冲突只跳过推送', () {
      final plan = BlacklistSyncPlan.diff(
        remote: const {1: '甲', 2: '乙'},
        officialUids: const {1},
        localRules: [uidRule(2, id: 1), uidRule(3, id: 2)],
        exemptUids: const {2},
        mode: BlacklistSyncMode.bidirectional,
      );

      expect(plan.toLocal.map((entry) => entry.uid), [2]);
      expect(plan.toRemote.map((entry) => entry.uid), [3]);
      expect(plan.conflicts.map((entry) => entry.uid), [2]);
    });
  });

  group('黑名单同步执行', () {
    test('双向先应用本地再推送，部分失败保留成功项', () async {
      final events = <String>[];
      final plan = BlacklistSyncPlan(
        toLocal: const [
          BlacklistSyncEntry(uid: 1),
          BlacklistSyncEntry(uid: 2),
        ],
        toRemote: const [
          BlacklistSyncEntry(uid: 3),
          BlacklistSyncEntry(uid: 4),
          BlacklistSyncEntry(uid: 5),
        ],
      );

      final result = await runBlacklistSync(
        plan: plan,
        applyRemote: (entries) async {
          events.add('local:${entries.map((entry) => entry.uid).join(',')}');
        },
        pushRemote: (entry) async {
          events.add('remote:${entry.uid}');
          return entry.uid == 4 ? '该用户不存在' : null;
        },
      );

      expect(events, ['local:1,2', 'remote:3', 'remote:4', 'remote:5']);
      expect(result.addedToLocal.map((entry) => entry.uid), [1, 2]);
      expect(result.pushedToB.map((entry) => entry.uid), [3, 5]);
      expect(result.failures, hasLength(1));
      expect(result.failures.single.entry.uid, 4);
      expect(result.failures.single.direction, BlacklistSyncDirection.localToB);
      expect(result.succeeded, isFalse);
    });

    test('本地镜像写入失败仍保留随后推送成功的结果', () async {
      final result = await runBlacklistSync(
        plan: const BlacklistSyncPlan(
          toLocal: [BlacklistSyncEntry(uid: 1)],
          toRemote: [BlacklistSyncEntry(uid: 2)],
        ),
        applyRemote: (_) async => throw StateError('写入失败'),
        pushRemote: (_) async => null,
      );

      expect(result.addedToLocal, isEmpty);
      expect(result.pushedToB.map((entry) => entry.uid), [2]);
      expect(result.failures.single.entry.uid, 1);
      expect(
        result.failures.single.direction,
        BlacklistSyncDirection.bToLocal,
      );
    });

    test('遇到风控立即停止，未执行项不会继续请求', () async {
      final pushed = <int>[];
      final result = await runBlacklistSync(
        plan: const BlacklistSyncPlan(
          toRemote: [
            BlacklistSyncEntry(uid: 1),
            BlacklistSyncEntry(uid: 2),
            BlacklistSyncEntry(uid: 3),
          ],
        ),
        applyRemote: (_) async {},
        pushRemote: (entry) async {
          pushed.add(entry.uid);
          return entry.uid == 2 ? '风控校验失败' : null;
        },
        isFatalError: (message) => message.contains('风控'),
      );

      expect(pushed, [1, 2]);
      expect(result.pushedToB.map((entry) => entry.uid), [1]);
      expect(result.failures.single.entry.uid, 2);
    });

    test('取消后保留已完成项，不再执行后续推送', () async {
      var cancelled = false;
      final pushed = <int>[];
      final result = await runBlacklistSync(
        plan: const BlacklistSyncPlan(
          toRemote: [
            BlacklistSyncEntry(uid: 1),
            BlacklistSyncEntry(uid: 2),
          ],
        ),
        applyRemote: (_) async {},
        pushRemote: (entry) async {
          pushed.add(entry.uid);
          cancelled = true;
          return null;
        },
        isCancelled: () => cancelled,
      );

      expect(pushed, [1]);
      expect(result.pushedToB.map((entry) => entry.uid), [1]);
      expect(result.cancelled, isTrue);
    });
  });
}
