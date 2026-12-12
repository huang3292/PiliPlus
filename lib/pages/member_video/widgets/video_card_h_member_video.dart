import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/hidden_overlay.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/progress_bar/video_progress_indicator.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/models/common/badge_type.dart';
import 'package:PiliPlus/models/common/stat_type.dart';
import 'package:PiliPlus/models_new/space/space_archive/item.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/dimension_ext.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 水平布局
class VideoCardHMemberVideo extends StatelessWidget {
  const VideoCardHMemberVideo({
    super.key,
    required this.videoItem,
    this.onTap,
    this.bvid,
    this.fromViewAid,
    this.ownerMid,
    this.ownerName,
  });
  final SpaceArchiveItem videoItem;
  final VoidCallback? onTap;
  final dynamic bvid;
  final String? fromViewAid;

  /// 空间主人 UID。投稿卡自己的 `owner.mid` 在 gRPC 解析时被置 0，
  /// 不补这个值的话，从空间点「隐藏此人」会写出一条 uid=0 的无效规则。
  final int? ownerMid;

  /// 空间主人昵称，只用于在规则里记一笔「这条是谁」，匹配仍然只认 UID。
  final String? ownerName;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: FilterStore.revision,
      builder: (context, _, _) {
        final decision = RecommendFilter.decisionFor(
          videoItem,
          uid: ownerMid,
          nickname: ownerName,
          videoId: int.tryParse(videoItem.param ?? ''),
          videoContext: VideoContext.space,
        );
        if (decision.shouldRemove) return const SizedBox.shrink();
        if (!decision.isHidden) return card(context);
        final key = ValueKey('space-arc-${videoItem.param ?? videoItem.bvid}');
        return decision.action == FilterAction.collapse
            ? HiddenCollapse(
                key: key,
                label: '已隐藏视频',
                decision: decision,
                child: card(context),
              )
            : HiddenOverlay(
                key: key,
                label: '已隐藏视频',
                decision: decision,
                child: card(context),
              );
      },
    );
  }

  Widget card(BuildContext context) {
    final theme = Theme.of(context);
    void onLongPress() => imageSaveDialog(
      title: videoItem.title,
      cover: videoItem.cover,
      bvid: videoItem.bvid,
    );
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          InkWell(
            onLongPress: onLongPress,
            onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
            onTap:
                onTap ??
                () {
                  final isPgc = videoItem.isPgc == true;
                  final isPugv = videoItem.isPugv == true;
                  if ((isPgc || isPugv) && videoItem.uri?.isNotEmpty == true) {
                    if (PageUtils.viewPgcFromUri(
                      videoItem.uri!,
                      isPgc: isPgc,
                    )) {
                      return;
                    }
                  }
                  if (videoItem.bvid == null || videoItem.cid == null) {
                    return;
                  }
                  bool isVertical = false;
                  if (videoItem.uri case final uri?) {
                    isVertical = uri.isVerticalFromUri;
                  }
                  PageUtils.toVideoPage(
                    bvid: videoItem.bvid,
                    cid: videoItem.cid!,
                    cover: videoItem.cover,
                    title: videoItem.title,
                    isVertical: isVertical,
                  );
                },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Style.safeSpace,
                vertical: 5,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: Style.aspectRatio,
                    child: LayoutBuilder(
                      builder: (context, boxConstraints) {
                        final double maxWidth = boxConstraints.maxWidth;
                        final double maxHeight = boxConstraints.maxHeight;
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            NetworkImgLayer(
                              src: videoItem.cover,
                              width: maxWidth,
                              height: maxHeight,
                            ),
                            if (fromViewAid == videoItem.param)
                              const Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: Style.mdRadius,
                                    color: Colors.black54,
                                  ),
                                  child: Center(
                                    child: Text(
                                      '上次观看',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        letterSpacing: 5,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (videoItem.badges?.isNotEmpty == true)
                              PBadge(
                                text: videoItem.badges!
                                    .map((item) => item.text)
                                    .join('|'),
                                right: 6.0,
                                top: 6.0,
                                type: videoItem.badges!.first.text == '充电专属'
                                    ? PBadgeType.error
                                    : PBadgeType.primary,
                              ),
                            if (videoItem.history != null) ...[
                              Builder(
                                builder: (context) {
                                  try {
                                    return Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: VideoProgressIndicator(
                                        color: theme.colorScheme.primary,
                                        backgroundColor: theme
                                            .colorScheme
                                            .secondaryContainer,
                                        progress:
                                            videoItem.history!.progress! /
                                            videoItem.history!.duration!,
                                      ),
                                    );
                                  } catch (_) {
                                    return const SizedBox.shrink();
                                  }
                                },
                              ),
                              Builder(
                                builder: (context) {
                                  try {
                                    return PBadge(
                                      text:
                                          videoItem.history!.progress ==
                                              videoItem.history!.duration
                                          ? '已看完'
                                          : '${DurationUtils.formatDuration(videoItem.history!.progress)}/${DurationUtils.formatDuration(videoItem.history!.duration)}',
                                      right: 6.0,
                                      bottom: 6.0,
                                      type: PBadgeType.gray,
                                    );
                                  } catch (_) {
                                    return PBadge(
                                      text: DurationUtils.formatDuration(
                                        videoItem.duration,
                                      ),
                                      right: 6.0,
                                      bottom: 6.0,
                                      type: PBadgeType.gray,
                                    );
                                  }
                                },
                              ),
                            ] else if (videoItem.duration > 0)
                              PBadge(
                                text: DurationUtils.formatDuration(
                                  videoItem.duration,
                                ),
                                right: 6.0,
                                bottom: 6.0,
                                type: PBadgeType.gray,
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  content(context, theme),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            right: 12,
            width: 29,
            height: 29,
            child: VideoPopupMenu(
              iconSize: 17,
              videoItem: videoItem,
              videoContext: VideoContext.space,
              ownerMid: ownerMid,
            ),
          ),
        ],
      ),
    );
  }

  Widget content(BuildContext context, ThemeData theme) {
    final isCurr =
        fromViewAid == videoItem.param ||
        (videoItem.bvid != null && videoItem.bvid == bvid);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              videoItem.title,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontWeight: isCurr ? FontWeight.bold : null,
                fontSize: theme.textTheme.bodyMedium!.fontSize,
                height: 1.42,
                letterSpacing: 0.3,
                color: isCurr ? theme.colorScheme.primary : null,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            videoItem.season != null
                ? DateFormatUtils.dateFormat(videoItem.season!.mtime)
                : videoItem.publishTimeText ?? '',
            maxLines: 1,
            style: TextStyle(
              fontSize: 12,
              height: 1,
              color: theme.colorScheme.outline,
              overflow: TextOverflow.clip,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            spacing: 8,
            children: [
              StatWidget(
                type: StatType.play,
                value: videoItem.stat.view,
              ),
              StatWidget(
                type: StatType.danmaku,
                value: videoItem.stat.danmu,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
