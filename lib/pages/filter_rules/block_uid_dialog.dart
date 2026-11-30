import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/pages/filter_rules/conflict.dart';
import 'package:PiliPlus/pages/filter_rules/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

enum HideDefaultMode {
  ask('询问'),
  item('仅隐藏本条'),
  current('隐藏此人当前范围'),
  all('隐藏此人全部范围');

  const HideDefaultMode(this.label);
  final String label;

  static HideDefaultMode parse(Object? value) {
    for (final mode in values) {
      if (mode.name == value) return mode;
    }
    return ask;
  }
}

/// 评论/视频/动态里的隐藏入口。itemId 由调用方传入，只有它存在时
/// 才允许「仅隐藏本条」；官方拉黑和本地隐藏分开，撤销只针对本地规则。
Future<void> showBlockUserDialog(
  BuildContext context, {
  required int uid,
  required String? nickname,
  required Set<FilterTarget> presets,
  int? itemId,
  VoidCallback? onBlocked,
}) {
  return showDialog(
    context: context,
    builder: (_) => _BlockUserDialog(
      uid: uid,
      nickname: nickname ?? '',
      presets: presets,
      itemId: itemId,
      onBlocked: onBlocked,
    ),
  );
}

class _BlockUserDialog extends StatefulWidget {
  final int uid;
  final String nickname;
  final Set<FilterTarget> presets;
  final int? itemId;
  final VoidCallback? onBlocked;

  const _BlockUserDialog({
    required this.uid,
    required this.nickname,
    required this.presets,
    this.itemId,
    this.onBlocked,
  });

  @override
  State<_BlockUserDialog> createState() => _BlockUserDialogState();
}

class _BlockUserDialogState extends State<_BlockUserDialog> {
  late final Set<FilterTarget> _selected = {...widget.presets};
  HideDefaultMode _mode = HideDefaultMode.parse(Pref.hideDefaultMode);
  bool _alsoOfficialBlacklist = false;

  bool get _canUseItem =>
      widget.itemId != null && widget.itemId! > 0 && widget.presets.length == 1;
  bool get _isItem => _mode == HideDefaultMode.item;

  FilterExempt? get _exempt => FilterStore.exemptOf(widget.uid);

  Set<FilterTarget> get _targets => switch (_mode) {
    HideDefaultMode.all => kFilterScopes.toSet(),
    HideDefaultMode.current => {...widget.presets},
    HideDefaultMode.ask => {..._selected},
    HideDefaultMode.item => {...widget.presets},
  };

  bool get _canConfirm =>
      widget.uid > 0 && (_isItem ? _canUseItem : _targets.isNotEmpty);

  @override
  void initState() {
    super.initState();
    if (_mode == HideDefaultMode.item && !_canUseItem)
      _mode = HideDefaultMode.ask;
  }

  Future<void> _confirm() async {
    if (widget.uid <= 0) {
      SmartDialog.showToast('该条目没有有效作者 UID，无法按用户隐藏');
      return;
    }
    final mode = _mode;
    final targets = {..._targets};
    final alsoBlacklist = _alsoOfficialBlacklist;
    final exempt = _exempt;
    final messenger = ScaffoldMessenger.of(context);
    if (alsoBlacklist && !Accounts.main.isLogin) {
      SmartDialog.showToast('未登录只能使用本地隐藏');
      return;
    }
    if (exempt != null &&
        !await confirmExemptConflicts(context, [exempt], action: '这次隐藏')) {
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    Pref.hideDefaultMode = mode.name;

    final HideTransaction transaction;
    if (mode == HideDefaultMode.item) {
      transaction = await FilterStore.blockItem(
        widget.presets.first,
        widget.itemId!,
        uid: widget.uid,
      );
    } else {
      transaction = await FilterStore.blockUid(
        widget.uid,
        targets,
        name: widget.nickname,
      );
    }
    var officialAdded = false;
    if (alsoBlacklist) {
      final res = await VideoHttp.relationMod(
        mid: widget.uid,
        act: 5,
        reSrc: 11,
      );
      if (!res.isSuccess) {
        res.toast();
      } else {
        officialAdded = true;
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

    final scopeText = mode == HideDefaultMode.item
        ? '这一条'
        : targets.map((target) => target.label).join('、');
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '已隐藏${widget.nickname.isEmpty ? '' : ' ${widget.nickname}'}的$scopeText'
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
                          HideUndoResult.blocked =>
                            '规则或名单后来被改过，为避免覆盖你的修改，没有自动撤销',
                        },
                      ),
                    ),
                  );
                },
              )
            : null,
      ),
    );
    widget.onBlocked?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints.tightFor(width: 390),
      title: Text(_isItem ? '隐藏这一条' : '隐藏 ${widget.nickname}'),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('本次怎么隐藏', theme),
              for (final mode in HideDefaultMode.values)
                RadioListTile<HideDefaultMode>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(mode.label, style: theme.textTheme.bodyMedium),
                  value: mode,
                  groupValue: _mode,
                  onChanged: mode == HideDefaultMode.item && !_canUseItem
                      ? null
                      : (value) => setState(() => _mode = value!),
                ),
              if (_mode == HideDefaultMode.ask) ...[
                _label('隐藏他的（可多选）', theme),
                for (final target in kFilterScopes)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      target.label,
                      style: theme.textTheme.bodyMedium,
                    ),
                    value: _selected.contains(target),
                    onChanged: (value) => setState(() {
                      if (value ?? false) {
                        _selected.add(target);
                      } else {
                        _selected.remove(target);
                      }
                    }),
                  ),
              ] else if (!_isItem) ...[
                _label(
                  '本次范围：${_targets.map((target) => target.label).join('、')}',
                  theme,
                ),
              ],
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '同时加入 B 站官方黑名单',
                  style: theme.textTheme.bodyMedium,
                ),
                subtitle: Text(
                  Accounts.main.isLogin
                      ? '换设备也生效，但对方会知道你拉黑了他；'
                            'B 站黑名单不分范围。撤销只解除本地隐藏，官方拉黑要去黑名单页解除'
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
              if (_exempt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '此人已在例外名单，保存时会先问你如何处理',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _addExempt,
          child: const Text('加入例外名单'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('取消', style: TextStyle(color: theme.colorScheme.outline)),
        ),
        FilledButton(
          onPressed: _canConfirm ? _confirm : null,
          child: const Text('隐藏'),
        ),
      ],
    );
  }

  Widget _label(String text, ThemeData theme) => Padding(
    padding: const EdgeInsets.only(bottom: 4, top: 6),
    child: Text(
      text,
      style: theme.textTheme.bodySmall ?? const TextStyle(fontSize: 13),
    ),
  );

  Future<void> _addExempt() async {
    Navigator.of(context).pop();
    await FilterStore.exemptUid(widget.uid, name: widget.nickname);
    SmartDialog.showToast('已把 ${widget.nickname} 加入例外名单');
  }
}
