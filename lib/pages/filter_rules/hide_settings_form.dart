import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/hide_defaults.dart';
import 'package:material_ui/material_ui.dart';

class HideSettingsForm extends StatefulWidget {
  final HideDefaults initial;
  final ValueChanged<HideDefaults> onChanged;

  const HideSettingsForm({
    super.key,
    required this.initial,
    required this.onChanged,
  });

  @override
  State<HideSettingsForm> createState() => _HideSettingsFormState();
}

class _HideSettingsFormState extends State<HideSettingsForm> {
  late Set<FilterTarget> _targets;
  late FilterAction _action;
  late Set<VideoContext> _videoContexts;
  late Set<DynamicContext> _dynamicContexts;

  @override
  void initState() {
    super.initState();
    _targets = {...widget.initial.targets};
    _action = widget.initial.action;
    _videoContexts = {...widget.initial.videoContexts};
    _dynamicContexts = {...widget.initial.dynamicContexts};
  }

  void _emit() {
    widget.onChanged(
      HideDefaults(
        targets: {..._targets},
        action: _action,
        videoContexts: {..._videoContexts},
        dynamicContexts: {..._dynamicContexts},
      ),
    );
  }

  void _toggle<T>(Set<T> values, T value, bool checked) {
    setState(() {
      if (checked) {
        values.add(value);
      } else {
        values.remove(value);
      }
    });
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('生效范围', theme),
        for (final target in const [
          FilterTarget.video,
          FilterTarget.dyn,
          FilterTarget.reply,
        ])
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(target.label, style: theme.textTheme.bodyMedium),
            value: _targets.contains(target),
            onChanged: (value) => _toggle(_targets, target, value ?? false),
          ),
        _label('隐藏动作', theme),
        for (final action in FilterAction.values)
          RadioListTile<FilterAction>(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(action.label, style: theme.textTheme.bodyMedium),
            value: action,
            groupValue: _action,
            onChanged: (value) {
              if (value == null) return;
              setState(() => _action = value);
              _emit();
            },
          ),
        if (_targets.contains(FilterTarget.video)) ...[
          _label('视频生效场景', theme),
          for (final context in VideoContext.values)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(context.label, style: theme.textTheme.bodyMedium),
              value: _videoContexts.contains(context),
              onChanged: (value) =>
                  _toggle(_videoContexts, context, value ?? false),
            ),
        ],
        if (_targets.contains(FilterTarget.dyn)) ...[
          _label('动态生效场景', theme),
          for (final context in DynamicContext.values)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(context.label, style: theme.textTheme.bodyMedium),
              value: _dynamicContexts.contains(context),
              onChanged: (value) =>
                  _toggle(_dynamicContexts, context, value ?? false),
            ),
        ],
      ],
    );
  }

  Widget _label(String text, ThemeData theme) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4),
    child: Text(
      text,
      style: theme.textTheme.bodySmall ?? const TextStyle(fontSize: 13),
    ),
  );
}
