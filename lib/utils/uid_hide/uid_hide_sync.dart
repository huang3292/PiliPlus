import 'package:PiliPlus/http/black.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_store.dart';

enum UidHideSyncMode { push, pull, both }

class UidHideSync {
  UidHideSync._();

  static Future<UidHideSyncResult> run(UidHideSyncMode mode) async {
    final store = UidHideStore.instance;
    int pushed = 0;

    if (mode == UidHideSyncMode.push || mode == UidHideSyncMode.both) {
      final local = store.equalsUids;
      final remote = await _fetchRemoteMids();
      if (remote == null) {
        return UidHideSyncResult.failure('拉取 B 站黑名单失败');
      }
      for (final mid in local) {
        if (!remote.contains(mid)) {
          final res = await VideoHttp.relationMod(
            mid: mid,
            act: 5,
            reSrc: 11,
          );
          if (!res.isSuccess) {
            return UidHideSyncResult.failure('推送 UID $mid 失败');
          }
          pushed++;
        }
      }
      logger.d('已推送 $pushed 个 UID 到 B 站黑名单');
    }

    if (mode == UidHideSyncMode.pull || mode == UidHideSyncMode.both) {
      final remote = await _fetchRemoteMids();
      if (remote == null) {
        return UidHideSyncResult.failure('拉取 B 站黑名单失败');
      }
      final added = store.importUids(remote);
      return UidHideSyncResult.success('已从 B 站黑名单导入 $added 个 UID 规则');
    }

    return UidHideSyncResult.success('已推送 $pushed 个 UID 到 B 站黑名单');
  }

  static Future<Set<int>?> _fetchRemoteMids() async {
    try {
      final mids = <int>{};
      int pn = 1;
      while (pn <= 20) {
        final res = await BlackHttp.blackList(pn: pn, ps: 50);
        if (!res.isSuccess) {
          return null;
        }
        final data = res.dataOrNull;
        if (data == null) {
          return null;
        }
        final list = data.list;
        if (list == null || list.isEmpty) {
          break;
        }
        for (final item in list) {
          final mid = item.mid;
          if (mid != null) {
            mids.add(mid);
          }
        }
        if (mids.length >= (data.total ?? 0)) {
          break;
        }
        pn++;
      }
      return mids;
    } catch (e) {
      logger.e('拉取黑名单异常: $e');
      return null;
    }
  }
}

class UidHideSyncResult {
  const UidHideSyncResult._({
    required this.success,
    required this.message,
  });

  final bool success;
  final String message;

  factory UidHideSyncResult.success(String message) =>
      UidHideSyncResult._(success: true, message: message);

  factory UidHideSyncResult.failure(String message) =>
      UidHideSyncResult._(success: false, message: message);
}
