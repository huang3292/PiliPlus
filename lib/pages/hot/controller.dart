import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/model_hot_video_item.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';

class HotController
    extends CommonListController<List<HotVideoItemModel>, HotVideoItemModel>
    with RefreshImplMixin {
  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  bool get continueWhenEmpty => true;

  @override
  List<HotVideoItemModel>? getDataList(List<HotVideoItemModel> response) {
    if (response.isEmpty) isEnd = true;
    return response
        .where(
          (item) =>
              RecommendFilter.filter(
                item,
                zone: item.filterZone,
                checkDuration: false,
                videoContext: VideoContext.hot,
              ) !=
              null,
        )
        .toList(growable: false);
  }

  @override
  Future<LoadingState<List<HotVideoItemModel>>> customGetData() =>
      VideoHttp.hotVideoList(
        pn: page,
        ps: 20,
      );
}
