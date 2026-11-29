import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyThenDataController extends CommonListController<List<int>, int> {
  int calls = 0;

  @override
  bool get continueWhenEmpty => true;

  @override
  Future<LoadingState<List<int>>> customGetData() async {
    calls++;
    return Success(calls == 1 ? const [] : const [2]);
  }

  @override
  List<int> getDataList(List<int> response) => response;
}

void main() {
  test('过滤后整页为空时继续下一页，不提前结束', () async {
    final controller = _EmptyThenDataController();
    await controller.queryData();
    expect(controller.calls, 2);
    expect(controller.loadingState.value.dataOrNull, [2]);
    controller.onClose();
  });
}
