import 'package:PiliPlus/grpc/bilibili/app/interfaces/v1.pb.dart'
    show Arc, SearchArchiveReply;
import 'package:PiliPlus/grpc/space.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/member.dart';
import 'package:PiliPlus/models/common/member/search_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/member_search/controller.dart';
import 'package:PiliPlus/utils/filter/author_profile.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_judge.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:fixnum/fixnum.dart' show Int64;

class MemberSearchChildController extends CommonListController {
  MemberSearchChildController(this.controller, this.searchType);

  final MemberSearchController controller;
  final MemberSearchType searchType;

  // archive
  late final _ps = Int64(20);
  late final _midInt64 = Int64(int.parse(controller.mid));

  // dynamic
  String? offset;

  @override
  bool get continueWhenEmpty => true;

  @override
  void checkIsEnd(int length) {
    // 只有投稿按 total/ps 推算页数；动态搜索走 offset 分页，total 可能缺失，
    // 拿它判断会把第一页之后全部截断，动态的终止只看 hasMore。
    if (searchType != MemberSearchType.archive) return;
    final count = controller.counts[searchType.index];
    if (count > 0 && page >= (count / 20).ceil()) {
      isEnd = true;
    }
  }

  @override
  List? getDataList(response) {
    switch (searchType) {
      case MemberSearchType.archive:
        SearchArchiveReply data = response;
        final count = data.total.toInt();
        controller.counts[searchType.index] = count;
        if (count > 0 && page >= (count / 20).ceil()) isEnd = true;
        return data.archives
            .where(
              (item) =>
                  !FilterJudge.decide(
                    target: FilterTarget.video,
                    subject: _archiveSubject(item),
                    videoContext: VideoContext.search,
                  ).shouldRemove,
            )
            .toList(growable: false);
      case MemberSearchType.dynamic:
        DynamicsDataModel data = response;
        offset = data.offset;
        if (data.hasMore == false) {
          isEnd = true;
        }
        controller.counts[searchType.index] = data.total ?? 0;
        return data.items;
    }
  }

  FilterSubject _archiveSubject(Arc item) {
    final archive = item.archive;
    final uid = archive.author.mid.toInt();
    final profile = AuthorProfileCache.of(uid);
    if (profile == null) AuthorProfileCache.ensure([uid]);
    return FilterSubject(
      uid: uid,
      nickname: archive.author.name,
      videoId: archive.aid.toInt(),
      videoTitle: archive.title,
      level: profile?.level,
      officialType: profile?.officialType,
      vipType: profile?.vipType,
      vipStatus: profile?.vipStatus,
    );
  }

  @override
  Future<void> onRefresh() {
    offset = null;
    return super.onRefresh();
  }

  @override
  Future<LoadingState> customGetData() {
    return switch (searchType) {
      MemberSearchType.archive => SpaceGrpc.searchArchive(
        mid: _midInt64,
        pn: page,
        ps: _ps,
        keyword: controller.editingController.text,
      ),
      MemberSearchType.dynamic => MemberHttp.dynSearch(
        mid: controller.mid,
        pn: page,
        offset: offset ?? '',
        keyword: controller.editingController.text,
      ),
    };
  }
}
