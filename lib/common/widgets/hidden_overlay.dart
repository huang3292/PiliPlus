import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:material_ui/material_ui.dart';

/// 命中隐藏规则后盖在原条目上的占位层。尺寸与点击区域跟原条目一致，
/// 点一下只展开这一条，不会解除规则；列表的分页、计数都按「条目还在」处理。
class HiddenOverlay extends StatefulWidget {
  final Widget child;
  final String label;
  final FilterDecision decision;

  const HiddenOverlay({
    super.key,
    required this.label,
    required this.decision,
    required this.child,
  });

  @override
  State<HiddenOverlay> createState() => _HiddenOverlayState();
}

/// 用户点开遮罩打一条日志：排查「点了没反应」时能确认是渲染没接上还是点偏了。
void _logReveal(
  String kind,
  String label,
  FilterDecision decision,
) => FilterLog.event(
  kind,
  '展开「${FilterLog.clip(label, 12)}」'
  '${decision.snippet == null ? '' : ' · 命中「${FilterLog.clip(decision.snippet, 16)}」'}',
);

class _HiddenOverlayState extends State<HiddenOverlay> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    if (_revealed) return widget.child;
    final colorScheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        IgnorePointer(child: Opacity(opacity: 0, child: widget.child)),
        Positioned.fill(
          child: Material(
            color: colorScheme.secondaryContainer,
            child: InkWell(
              onTap: () {
                _logReveal('遮罩', widget.label, widget.decision);
                setState(() => _revealed = true);
              },
              // 遮罩高度跟着原条目走：楼中楼那种只有一两行的短条目装不下
              // 图标 + 两行字，硬塞会 RenderFlex overflow（真机是黄黑条纹）。
              // 按可用高度分三档，矮条目自动降级成更紧凑的样式。
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final height = constraints.maxHeight;
                  if (height < 30) {
                    return Center(
                      child: Icon(
                        Icons.visibility_off_outlined,
                        size: 16,
                        color: colorScheme.onSecondaryContainer,
                      ),
                    );
                  }
                  if (height < 52) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.visibility_off_outlined,
                              size: 16,
                              color: colorScheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${widget.label} · ${_reasonText()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.visibility_off_outlined,
                            size: 20,
                            color: colorScheme.onSecondaryContainer,
                          ),
                          const SizedBox(height: 2),
                          Flexible(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              _reasonText(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.onSecondaryContainer
                                    .withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _reasonText() {
    final snippet = widget.decision.snippet;
    final reason = widget.decision.reason;
    final head = snippet == null
        ? reason
        : '命中「$snippet」${reason.isEmpty ? '' : ' · $reason'}';
    return head.isEmpty ? '点击展开' : '$head · 点击展开';
  }
}

class HiddenCollapse extends StatefulWidget {
  final Widget child;
  final String label;
  final FilterDecision decision;

  const HiddenCollapse({
    super.key,
    required this.child,
    required this.label,
    required this.decision,
  });

  @override
  State<HiddenCollapse> createState() => _HiddenCollapseState();
}

class _HiddenCollapseState extends State<HiddenCollapse> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    if (_revealed) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final source = widget.decision.rule?.source ?? widget.decision.source;
    final title = '${widget.label}${source == null ? '' : '（${source.label}）'}';
    final snippet = widget.decision.snippet;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 双列网格的格子有固定高度，把内容居中铺满才不会像「半截空卡」；
        // 单列列表高度不受限，保持一条窄条。
        final tall =
            constraints.hasBoundedHeight && constraints.maxHeight >= 120;
        return Material(
          color: colors.secondaryContainer,
          child: InkWell(
            onTap: () {
              _logReveal('折叠', widget.label, widget.decision);
              setState(() => _revealed = true);
            },
            child: tall
                ? _tallLayout(colors, title, snippet)
                : _rowLayout(colors, title, snippet),
          ),
        );
      },
    );
  }

  Widget _rowLayout(ColorScheme colors, String title, String? snippet) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          Icon(
            Icons.visibility_off_outlined,
            size: 18,
            color: colors.onSecondaryContainer,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              snippet == null ? title : '$title · 命中「$snippet」',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: colors.onSecondaryContainer,
              ),
            ),
          ),
          Text('展开', style: TextStyle(fontSize: 13, color: colors.primary)),
        ],
      ),
    );
  }

  Widget _tallLayout(ColorScheme colors, String title, String? snippet) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.visibility_off_outlined,
            size: 26,
            color: colors.onSecondaryContainer,
          ),
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: colors.onSecondaryContainer),
          ),
          if (snippet != null) ...[
            const SizedBox(height: 4),
            Text(
              '命中「$snippet」',
              maxLines: 1,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSecondaryContainer.withValues(alpha: 0.75),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text('点击展开', style: TextStyle(fontSize: 12, color: colors.primary)),
        ],
      ),
    );
  }
}
