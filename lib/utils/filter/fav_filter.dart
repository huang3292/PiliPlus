import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/models_new/media_list/media_list.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_judge.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';

/// 收藏夹卡片展示的是 `upper`（视频作者），不是收藏夹创建者。
abstract final class FavFilter {
  static FilterDecision decide(FavDetailItemModel item) => FilterJudge.decide(
    target: FilterTarget.video,
    subject: FilterSubject(
      uid: item.upper?.mid,
      nickname: item.upper?.name,
      videoId: item.id,
      videoTitle: item.title,
    ),
    videoContext: VideoContext.favorite,
  );

  static FilterDecision decideMedia(MediaListItemModel item) =>
      FilterJudge.decide(
        target: FilterTarget.video,
        subject: FilterSubject(
          uid: item.upper?.mid,
          nickname: item.upper?.name,
          videoId: item.aid,
          videoTitle: item.title,
        ),
        videoContext: VideoContext.favorite,
      );
}
