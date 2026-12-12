import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/pages/filter_rules/conflict.dart';
import 'package:PiliPlus/pages/filter_rules/hide_settings_form.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:PiliPlus/utils/filter/hide_defaults.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> hideUserWithDefaults(
  BuildContext context, {
  required int uid,
  required String? nickname,
  required Set<FilterTarget> presets,
  int? itemId,
  VideoContext? videoContext,
  DynamicContext? dynamicContext,
  VoidCallback? onBlocked,
}) async {
  final settings = _withCurrentContext(
    FilterStore.defaults,
    videoContext: videoContext,
    dynamicContext: dynamicContext,
  );
  await _performHide(
    context,
    uid: uid,
    nickname: nickname,
    presets: presets,
    itemId: itemId,
    settings: settings,
    itemOnly: false,
    alsoOfficial: false,
    onBlocked: onBlocked,
  );
}

/// 条目菜单里的「仅隐藏本条」：不按用户，只藏这一条。
Future<void> hideItemOnly(
  BuildContext context, {
  required int itemId,
  required FilterTarget target,
  int? uid,
  VideoContext? videoContext,
  DynamicContext? dynamicContext,
  VoidCallback? onBlocked,
}) {
  final settings = _withCurrentContext(
    FilterStore.defaults,
    videoContext: videoContext,
    dynamicContext: dynamicContext,
  );
  return _performHide(
    context,
    uid: uid ?? 0,
    nickname: null,
    presets: {target},
    itemId: itemId,
    settings: settings,
    itemOnly: true,
    alsoOfficial: false,
    onBlocked: onBlocked,
  );
}

Future<void> showBlockUserDialog(
  BuildContext context, {
  required int uid,
  required String? nickname,
  required Set<FilterTarget> presets,
  int? itemId,
  VideoContext? videoContext,
  DynamicContext? dynamicContext,
  VoidCallback? onBlocked,
}) {
  final initial = _withCurrentContext(
    FilterStore.defaults,
    videoContext: videoContext,
    dynamicContext: dynamicContext,
  );
  return showDialog(
    context: context,
    builder: (_) => _BlockUserDialog(
      uid: uid,
      nickname: nickname ?? '',
      presets: presets,
      itemId: itemId,
      initial: initial,
      onBlocked: onBlocked,
    ),
  );
}

HideDefaults _withCurrentContext(
  HideDefaults base, {
  VideoContext? videoContext,
  DynamicContext? dynamicContext,
}) => HideDefaults(
  targets: {...base.targets},
  action: base.action,
  videoContexts: {
    ...base.videoContexts,
    if (videoContext != null) videoContext,
  },
  dynamicContexts: {
    ...base.dynamicContexts,
    if (dynamicContext != null) dynamicContext,
  },
);

Future<bool> _performHide(
  BuildContext context, {
  required int uid,
  required String? nickname,
  required Set<FilterTarget> presets,
  required int? itemId,
  required HideDefaults settings,
  required bool itemOnly,
  required bool alsoOfficial,
  VoidCallback? onBlocked,
}) async {
  if (uid <= 0 && !itemOnly) {
    SmartDialog.showToast('该条目没有有效作者 UID，无法按用户隐藏');
    return false;
  }
  if (!itemOnly && settings.targets.isEmpty) {
    SmartDialog.showToast('请至少选择一个生效范围');
    return false;
  }
  if (itemOnly && (itemId == null || itemId <= 0 || presets.length != 1)) {
    SmartDialog.showToast('该条目没有有效 ID，无法仅隐藏本条');
    return false;
  }
  if (alsoOfficial && !Accounts.main.isLogin) {
    SmartDialog.showToast('未登录只能使用本地隐藏');
    return false;
  }
  final exempt = FilterStore.exemptOf(uid);
  if (exempt != null &&
      !await confirmExemptConflicts(context, [exempt], action: '这次隐藏')) {
    return false;
  }
  if (!context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);

  final HideTransaction transaction;
  if (itemOnly) {
    transaction = await FilterStore.blockItem(
      presets.first,
      itemId!,
      uid: uid,
      action: settings.action,
      videoContexts: settings.targets.contains(FilterTarget.video)
          ? settings.videoContexts
          : null,
      dynamicContexts: settings.targets.contains(FilterTarget.dyn)
          ? settings.dynamicContexts
          : null,
    );
  } else {
    transaction = await FilterStore.blockUid(
      uid,
      settings.targets,
      name: nickname ?? '',
      action: settings.action,
      videoContexts: settings.targets.contains(FilterTarget.video)
          ? settings.videoContexts
          : null,
      dynamicContexts: settings.targets.contains(FilterTarget.dyn)
          ? settings.dynamicContexts
          : null,
    );
  }

  var officialAdded = false;
  if (alsoOfficial) {
    final res = await VideoHttp.relationMod(
      mid: uid,
      act: 5,
      reSrc: 11,
    );
    if (!res.isSuccess) {
      res.toast();
    } else {
      officialAdded = true;
      await FilterStore.addOfficialBlacklist(
        uid,
        name: nickname ?? '',
        accountMid: Accounts.main.mid,
      );
    }
  }

  final undoToken = HideTransaction(
    previous: transaction.previous,
    post: transaction.post,
    created: transaction.created,
    changed: transaction.changed || exempt != null,
    previousExempt: exempt ?? transaction.previousExempt,
    exemptsAfter: transaction.exemptsAfter,
    revision: FilterStore.revision.value,
  );
  final scopeText = itemOnly
      ? '这一条'
      : settings.targets.map((target) => target.label).join('、');
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        '已隐藏${nickname == null || nickname.isEmpty ? '' : ' $nickname'}的$scopeText'
        '${officialAdded ? '；官方拉黑不会随本地撤销解除' : ''}',
      ),
      action: undoToken.changed
          ? SnackBarAction(
              label: '撤销',
              onPressed: () async {
                final result = await FilterStore.undoHide(undoToken);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      switch (result) {
                        HideUndoResult.undone => '已撤销这次本地隐藏',
                        HideUndoResult.onlyExemptRestored =>
                          '规则后来被改过，没有回滚；这次移除的例外已单独恢复',
                        HideUndoResult.blocked => '规则或名单后来被改过，为避免覆盖你的修改，没有自动撤销',
                      },
                    ),
                  ),
                );
              },
            )
          : null,
    ),
  );
  onBlocked?.call();
  return true;
}

class _BlockUserDialog extends StatefulWidget {
  final int uid;
  final String nickname;
  final Set<FilterTarget> presets;
  final int? itemId;
  final HideDefaults initial;
  final VoidCallback? onBlocked;

  const _BlockUserDialog({
    required this.uid,
    required this.nickname,
    required this.presets,
    this.itemId,
    required this.initial,
    this.onBlocked,
  });

  @override
  State<_BlockUserDialog> createState() => _BlockUserDialogState();
}

class _BlockUserDialogState extends State<_BlockUserDialog> {
  late HideDefaults _draft;
  bool _itemOnly = false;
  bool _alsoOfficialBlacklist = false;

  bool get _canUseItem =>
      widget.itemId != null && widget.itemId! > 0 && widget.presets.length == 1;

  bool get _canConfirm =>
      widget.uid > 0 &&
      (_itemOnly
          ? _canUseItem
          : _draft.targets.isNotEmpty &&
                (!_draft.targets.contains(FilterTarget.video) ||
                    _draft.videoContexts.isNotEmpty) &&
                (!_draft.targets.contains(FilterTarget.dyn) ||
                    _draft.dynamicContexts.isNotEmpty));

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
  }

  Future<void> _confirm({required bool saveAsDefault}) async {
    if (!_canConfirm) return;
    final settings = _draft;
    final itemOnly = _itemOnly;
    final alsoOfficial = _alsoOfficialBlacklist;
    final done = await _performHide(
      context,
      uid: widget.uid,
      nickname: widget.nickname,
      presets: widget.presets,
      itemId: widget.itemId,
      settings: settings,
      itemOnly: itemOnly,
      alsoOfficial: alsoOfficial,
      onBlocked: widget.onBlocked,
    );
    if (!done || !mounted) return;
    if (saveAsDefault && !itemOnly) {
      await FilterStore.saveDefaults(settings);
      SmartDialog.showToast('已保存为默认隐藏设置');
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints.tightFor(width: 390),
      title: Text(_itemOnly ? '隐藏这一条' : '隐藏 ${widget.nickname}'),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_canUseItem)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('仅隐藏本条', style: theme.textTheme.bodyMedium),
                  value: _itemOnly,
                  onChanged: (value) =>
                      setState(() => _itemOnly = value ?? false),
                ),
              if (!_itemOnly)
                HideSettingsForm(
                  initial: _draft,
                  onChanged: (value) => setState(() => _draft = value),
                ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '同时加入 B 站官方黑名单',
                  style: theme.textTheme.bodyMedium,
                ),
                subtitle: Text(
                  Accounts.main.isLogin
                      ? 'B 站拉黑为全局，不限本地范围；撤销只解除本地隐藏'
                      : '未登录只能使用本地隐藏',
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.outline,
                  ),
                ),
                value: _alsoOfficialBlacklist,
                onChanged: Accounts.main.isLogin
                    ? (value) => setState(
                        () => _alsoOfficialBlacklist = value ?? false,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _canConfirm ? () => _confirm(saveAsDefault: false) : null,
          child: const Text('仅这次'),
        ),
        TextButton(
          onPressed: _canConfirm && !_itemOnly
              ? () => _confirm(saveAsDefault: true)
              : null,
          child: const Text('保存为默认'),
        ),
      ],
    );
  }
}
