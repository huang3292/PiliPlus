import 'package:PiliPlus/utils/filter/filter_rule.dart';

class HideDefaults {
  final Set<FilterTarget> targets;
  final FilterAction action;
  final Set<VideoContext> videoContexts;
  final Set<DynamicContext> dynamicContexts;

  const HideDefaults({
    required this.targets,
    required this.action,
    required this.videoContexts,
    required this.dynamicContexts,
  });

  static const initial = HideDefaults(
    targets: {
      FilterTarget.reply,
      FilterTarget.video,
      FilterTarget.dyn,
    },
    action: FilterAction.collapse,
    videoContexts: {VideoContext.recommend, VideoContext.hot},
    dynamicContexts: {DynamicContext.main, DynamicContext.repost},
  );

  factory HideDefaults.fromJson(Map<dynamic, dynamic> json) {
    final targets = _values(json['targets'], FilterTarget.values);
    final videos = _values(json['videoContexts'], VideoContext.values);
    final dynamics = _values(json['dynamicContexts'], DynamicContext.values);
    final action = FilterAction.parse(json['action']) ?? FilterAction.collapse;
    final resolvedTargets = targets.isEmpty ? initial.targets : targets;
    final resolvedVideos =
        resolvedTargets.contains(FilterTarget.video) && videos.isEmpty
        ? initial.videoContexts
        : json['videoContexts'] is List
        ? videos
        : initial.videoContexts;
    final resolvedDynamics =
        resolvedTargets.contains(FilterTarget.dyn) && dynamics.isEmpty
        ? initial.dynamicContexts
        : json['dynamicContexts'] is List
        ? dynamics
        : initial.dynamicContexts;
    return HideDefaults(
      targets: resolvedTargets,
      action: action,
      videoContexts: resolvedVideos,
      dynamicContexts: resolvedDynamics,
    );
  }

  Map<String, dynamic> toJson() => {
    'targets': targets.map((e) => e.name).toList(),
    'action': action.name,
    'videoContexts': videoContexts.map((e) => e.name).toList(),
    'dynamicContexts': dynamicContexts.map((e) => e.name).toList(),
  };

  static Set<T> _values<T extends Enum>(Object? raw, List<T> values) {
    if (raw is! List) return <T>{};
    return <T>{
      for (final item in raw)
        for (final value in values)
          if (item == value.name) value,
    };
  }
}
