import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/filter/author_profile.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_judge.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

/// 视频列表的统一入口。
///
/// 分成两类，语义不一样，别再混着用：
/// - 「不够好看」：时长/播放量/点赞比阈值，命中就不进列表，属于推荐质量过滤；
/// - 「要隐藏」：自定义规则、B 站黑名单、迁移后的旧关键词规则，命中后条目照常入列表，
///   由卡片按设置渲染成占位卡或直接移除。
abstract final class RecommendFilter {
  static int minDurationForRcmd = Pref.minDurationForRcmd;
  static int minPlayForRcmd = Pref.minPlayForRcmd;
  static int minLikeRatioForRecommend = Pref.minLikeRatioForRecommend;
  static bool exemptFilterForFollowed = Pref.exemptFilterForFollowed;
  static bool applyFilterToRelatedVideos = Pref.applyFilterToRelatedVideos;

  /// [zone] 只有热门/排行/App 推荐给得到，缺了就不参与分区判定。
  /// 返回 null 表示这条不进列表；否则是隐藏结论，未命中为 pass。
  static FilterDecision? filter(
    BaseVideoItemModel item, {
    String? zone,
    bool checkDuration = true,
    bool checkQuality = true,
    VideoContext videoContext = VideoContext.other,
  }) {
    final followedExempt = item.isFollowed && exemptFilterForFollowed;
    if (checkQuality &&
        !followedExempt &&
        _tooWeak(item, checkDuration: checkDuration)) {
      return null;
    }
    final decision = decisionFor(
      item,
      zone: zone,
      videoContext: videoContext,
    );
    return decision.shouldRemove ? null : decision;
  }

  /// 只判隐藏，不碰质量阈值；卡片在规则变化后用它重算，避免撤销后仍显示占位。
  static FilterDecision decisionFor(
    BaseSimpleVideoItemModel item, {
    String? zone,
    int? uid,
    String? nickname,
    int? videoId,
    VideoContext videoContext = VideoContext.other,
  }) {
    final mid = uid ?? item.owner.mid;
    final profile = AuthorProfileCache.of(mid);
    // 规则用到等级/认证/会员时才去查，查回来会 revision++ 让卡片重算。
    if (profile == null) AuthorProfileCache.ensure([mid]);
    return FilterJudge.decide(
      target: FilterTarget.video,
      subject: FilterSubject(
        uid: mid,
        nickname: nickname ?? item.owner.name,
        videoId: videoId ?? (item is BaseVideoItemModel ? item.aid : null),
        videoTitle: item.title,
        videoZone: zone,
        level: profile?.level,
        officialType: profile?.officialType,
        vipType: profile?.vipType,
        vipStatus: profile?.vipStatus,
      ),
      videoContext: videoContext,
    );
  }

  static bool _tooWeak(
    BaseVideoItemModel item, {
    required bool checkDuration,
  }) {
    if (checkDuration) {
      final duration = item.duration;
      if (duration > 0 && duration < minDurationForRcmd) return true;
    }
    final stat = item.stat;
    final view = stat.view;
    final like = stat.like;
    if (view != null && view > -1 && view < minPlayForRcmd) return true;
    return like != null &&
        view != null &&
        view > -1 &&
        like > -1 &&
        like * 100 < minLikeRatioForRecommend * view;
  }
}
