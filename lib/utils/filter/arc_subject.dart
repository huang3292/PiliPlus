import 'package:PiliPlus/grpc/bilibili/app/interfaces/v1.pb.dart' show Arc;
import 'package:PiliPlus/utils/filter/author_profile.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';

/// gRPC 投稿卡（`Arc`）转成判定主体的唯一入口。
///
/// 列表控制器（决定这条要不要从数据里删掉）和卡片（决定占位/折叠怎么画）
/// 必须用同一份主体，否则会出现「列表没删、卡片也没遮」的静默漏判——
/// 这类问题在界面上看不出来，只会表现为规则时灵时不灵。
FilterSubject arcSubject(Arc item) {
  final archive = item.archive;
  final uid = archive.author.mid.toInt();
  // 等级/认证/会员按需补查，查回来会 bump revision 让卡片重算。
  final profile = AuthorProfileCache.of(uid);
  if (profile == null) AuthorProfileCache.ensure([uid]);
  final stat = archive.hasStat() ? archive.stat : null;
  // 0 一律当「接口没给」处理：gRPC 卡片在部分接口里统计字段是缺省的，
  // 当成真实值会让「低播放量」预设把整页清空。宁可漏藏不误藏。
  final view = stat != null && stat.hasView() && stat.view > 0
      ? stat.view
      : null;
  final like = stat != null && stat.hasLike() && stat.like >= 0
      ? stat.like
      : null;
  // 总时长（秒），缺省或 0 表示这条接口没给，交给阈值规则放行。
  final duration = archive.hasDuration() && archive.duration > 0
      ? archive.duration.toInt()
      : null;
  return FilterSubject(
    uid: uid,
    nickname: archive.author.name,
    videoId: archive.aid.toInt(),
    videoTitle: archive.title,
    level: profile?.level,
    officialType: profile?.officialType,
    vipType: profile?.vipType,
    vipStatus: profile?.vipStatus,
    videoView: view,
    // 和作者原来的判定口径一致：likes * 100 / view 就是百分比点赞率，
    // 整数除法对 `<阈值` 是等价的（floor(x) < n ⟺ x < n，n 为整数）。
    videoLikeRatio: view != null && like != null ? like * 100 ~/ view : null,
    videoDuration: duration,
  );
}
