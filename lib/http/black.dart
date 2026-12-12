import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/blacklist/data.dart';
import 'package:PiliPlus/models_new/blacklist/list.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:dio/dio.dart';

abstract final class BlackHttp {
  static Future<LoadingState<BlackListData>> blackList({
    required int pn,
    int ps = 50,
    CancelToken? cancelToken,
  }) async {
    final res = await Request().get(
      Api.blackList,
      queryParameters: {
        'pn': pn,
        'ps': ps,
        're_version': 0,
        'jsonp': 'jsonp',
        'csrf': Accounts.main.csrf,
      },
      cancelToken: cancelToken,
    );
    if (res.data['code'] == 0) {
      return Success(BlackListData.fromJson(res.data['data']));
    } else {
      return Error(res.data['message']);
    }
  }

  static Future<LoadingState<Map<int, String>>> blackListAll({
    CancelToken? cancelToken,
  }) async {
    final entries = <int, String>{};
    var page = 1;
    var received = 0;
    while (true) {
      if (cancelToken?.isCancelled ?? false) return const Error('已取消');
      final result = await blackList(pn: page, cancelToken: cancelToken);
      if (result case Success(:final response)) {
        final list = response.list ?? const <BlackListItem>[];
        for (final item in list) {
          final uid = item.mid;
          if (uid != null && uid > 0) {
            entries.putIfAbsent(uid, () => item.uname ?? '');
          }
        }
        received += list.length;
        final total = response.total;
        if (list.length < 50 || (total != null && received >= total)) {
          return Success(entries);
        }
        if (page >= 1000) return const Error('黑名单分页异常，请稍后重试');
        page++;
      } else if (result case Error(:final errMsg, :final code)) {
        return Error(errMsg, code: code);
      } else {
        return const Error('读取黑名单失败');
      }
    }
  }
}
