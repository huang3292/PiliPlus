import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:material_ui/material_ui.dart';

/// 所有保存隐藏规则的入口共用同一个例外冲突确认。
/// 返回 true 表示可以继续；选择保留例外时返回 false。
Future<bool> confirmExemptConflicts(
  BuildContext context,
  Iterable<FilterExempt> conflicts, {
  required String action,
}) async {
  final entries = conflicts.toList(growable: false);
  if (entries.isEmpty) return true;
  final remove = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('这些 UID 在例外名单里'),
      content: Material(
        type: MaterialType.transparency,
        child: Text(
          '${entries.map((entry) => entry.uid).join('、')} 的优先级高于隐藏规则，'
          '不处理的话$action不会对他们生效。',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('保留例外并取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('移除例外并继续'),
        ),
      ],
    ),
  );
  if (remove != true) return false;
  for (final entry in entries) {
    await FilterStore.removeExempt(entry.uid);
  }
  return true;
}
