import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_rule.dart';
import 'package:PiliPlus/utils/uid_hide/uid_hide_store.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

enum UidHideGateScope { item, user }

class UidHideGate extends StatefulWidget {
  const UidHideGate({
    super.key,
    required this.scene,
    required this.uid,
    required this.child,
    this.grid = false,
    this.scope = UidHideGateScope.item,
  });

  final UidHideScene scene;
  final Object? uid;
  final Widget child;
  final bool grid;
  final UidHideGateScope scope;

  @override
  State<UidHideGate> createState() => _UidHideGateState();
}

class _UidHideGateState extends State<UidHideGate> {
  String? _revealedKey;

  String _stateKey(UidHideRule rule) =>
      '${rule.key}|${rule.action.name}|${UidHideRule.normalizeUid(widget.uid)}|${widget.scope.name}';

  void _reveal(String key) {
    setState(() {
      _revealedKey = key;
    });
    logger.d('UidHideGate reveal $key');
  }

  Widget _buildInlinePlaceholder({
    required String key,
    required String text,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        child: InkWell(
          onTap: () => _reveal(key),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      UidHideStore.instance.revision.value;

      final rule = UidHideStore.instance.ruleFor(widget.scene, widget.uid);
      if (rule == null) return widget.child;
      if (rule.action == UidHideAction.hide) return const SizedBox.shrink();

      final key = _stateKey(rule);
      final revealed = _revealedKey == key;
      if (revealed) return widget.child;

      if (widget.scope == UidHideGateScope.user) {
        return _buildInlinePlaceholder(
          key: key,
          text: '已隐藏 · 点击显示',
        );
      }

      // 折叠（collapse）严格只占一行；只有多排视频（grid）才允许
      // 用整块 Card 遮罩代替折叠，其余场景一律紧凑一行。
      if (rule.action == UidHideAction.collapse && !widget.grid) {
        return _buildInlinePlaceholder(
          key: key,
          text: '已隐藏 ${rule.displayValue} 的内容 · 点击展开',
        );
      }

      if (widget.grid) {
        return Card(
          child: InkWell(
            onTap: () => _reveal(key),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.visibility_off_outlined),
                  const SizedBox(height: 8),
                  Text('已隐藏 ${rule.displayValue} 的内容'),
                  const SizedBox(height: 4),
                  Text(
                    rule.action == UidHideAction.mask ? '点击显示' : '点击展开',
                  ),
                ],
              ),
            ),
          ),
        );
      }

      // 遮罩（mask）在非 grid 场景整块占位，撑满方法由外层布局决定。
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Material(
          child: InkWell(
            onTap: () => _reveal(key),
            child: Text(
              '已隐藏 ${rule.displayValue} 的内容 · 点击显示',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
      );
    });
  }
}
