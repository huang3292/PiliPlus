import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/utils/filter/author_profile.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_judge.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';

/// 收藏夹卡片展示的是 `upper`（视频作者），不是收藏夹创建者。
abstract final class FavFilter {
  static FilterDecision decide(FavDetailItemModel item) => _decide(
    uid: item.upper?.mid,
    nickname: item.upper?.name,
    videoId: item.id,
    title: item.title,
  );

  static FilterDecision decideMedia(MediaListItemModel item) => _decide(
    uid: item.upper?.mid,
    nickname: item.upper?.name,
    videoId: item.aid,
    title: item.title,
  );

  static FilterDecision _decide({
    required int? uid,
    required String? nickname,
    required int? videoId,
    required String? title,
  }) {
    final profile = AuthorProfileCache.of(uid);
    if (profile == null) AuthorProfileCache.ensure([uid]);
    return FilterJudge.decide(
      target: FilterTarget.video,
      subject: FilterSubject(
        uid: uid,
        nickname: nickname,
        videoId: videoId,
        videoTitle: title,
        level: profile?.level,
        officialType: profile?.officialType,
        vipType: profile?.vipType,
        vipStatus: profile?.vipStatus,
      ),
      videoContext: VideoContext.favorite,
    );
  }
}
