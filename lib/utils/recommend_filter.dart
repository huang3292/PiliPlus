import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/filter/author_profile.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_judge.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

/// 视频列表的统一入口。
///
/// 这里的判定分两段，但都收敛到同一套规则上：
/// - 「够不够格进列表」：时长/播放量/点赞比这类阈值，原来是代码里的硬过滤，
///   现在是「内置预设」规则（动作固定为完全隐藏），只在推荐/热门/相关这类
///   位置生效；
/// - 「要不要隐藏」：自定义规则、B 站黑名单、迁移后的旧关键词规则，命中后
///   条目照常入列表，由卡片按设置渲染成占位卡或折叠条。
///
/// 阈值数据是否带进判定由调用方决定：热门页不带时长、相关视频受
/// 「过滤器也应用于相关视频」开关控制，缺的字段一律按放行处理。
abstract final class RecommendFilter {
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
    final decision = decisionFor(
      item,
      zone: zone,
      videoContext: videoContext,
      // 关注的人不看质量阈值（作者原来的豁免），也没有隐藏结论以外的用途。
      quality: checkQuality && !followedExempt,
      checkDuration: checkDuration,
    );
    return decision.shouldRemove ? null : decision;
  }

  /// 只判隐藏，不碰质量阈值；卡片在规则变化后用它重算，避免撤销后仍显示占位。
  ///
  /// [quality] 为 true 时才把播放量/点赞率/时长带进来——界面卡片自己重算时
  /// 不带，因为「够不够格进列表」在拉数据时已经判过了。
  static FilterDecision decisionFor(
    BaseSimpleVideoItemModel item, {
    String? zone,
    int? uid,
    String? nickname,
    int? videoId,
    VideoContext videoContext = VideoContext.other,
    bool quality = false,
    bool checkDuration = true,
  }) {
    final mid = uid ?? item.owner.mid;
    final profile = AuthorProfileCache.of(mid);
    // 规则用到等级/认证/会员时才去查，查回来会 revision++ 让卡片重算。
    if (profile == null) AuthorProfileCache.ensure([mid]);
    final full = quality && item is BaseVideoItemModel ? item : null;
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
        videoView: full == null ? null : _viewOf(full),
        videoLikeRatio: full == null ? null : _likeRatioOf(full),
        videoDuration: full == null || !checkDuration
            ? null
            : _durationOf(full),
      ),
      videoContext: videoContext,
    );
  }

  /// 播放量：`<= 0` 当作接口没给（宁可漏藏也不误藏）。
  static int? _viewOf(BaseVideoItemModel item) {
    final view = item.stat.view;
    return view != null && view > 0 ? view : null;
  }

  /// 点赞率(%)：和作者原来的口径一致，`like * 100 / view` 取整。
  /// 整数除法对 `<阈值` 是等价的（floor(x) < n ⟺ x < n，n 为整数）。
  static int? _likeRatioOf(BaseVideoItemModel item) {
    final view = item.stat.view;
    final like = item.stat.like;
    if (view == null || view <= 0 || like == null || like < 0) return null;
    return like * 100 ~/ view;
  }

  static int? _durationOf(BaseVideoItemModel item) {
    final duration = item.duration;
    return duration > 0 ? duration : null;
  }
}
