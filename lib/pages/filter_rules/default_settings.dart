import 'package:PiliPlus/pages/filter_rules/hide_settings_form.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:PiliPlus/utils/filter/hide_defaults.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showDefaultHideSettingsDialog(BuildContext context) {
  var draft = FilterStore.defaults;
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints.tightFor(width: 390),
      title: const Text('默认隐藏设置'),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: HideSettingsForm(
            initial: FilterStore.defaults,
            onChanged: (value) => draft = value,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () async {
            if (draft.targets.isEmpty ||
                (draft.targets.any(
                      (target) => target == FilterTarget.video,
                    ) &&
                    draft.videoContexts.isEmpty) ||
                (draft.targets.any(
                      (target) => target == FilterTarget.dyn,
                    ) &&
                    draft.dynamicContexts.isEmpty)) {
              SmartDialog.showToast('请至少选择一个范围和一个对应场景');
              return;
            }
            await FilterStore.saveDefaults(draft);
            if (context.mounted) Navigator.of(context).pop();
            SmartDialog.showToast('已保存默认隐藏设置');
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}
