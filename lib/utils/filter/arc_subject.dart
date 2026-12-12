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
