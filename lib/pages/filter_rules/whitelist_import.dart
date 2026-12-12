/// 从「关注」或「粉丝」单向导入例外名单（白名单）。
///
/// 白名单是本地概念，B 站没有对应对象，所以只能读、不能回写；这里也只做导入，
/// 不改动任何 B 站数据。人数多时按 50 人一页拉取，最多 20 页（1000 人），
/// 避免一次把整个关注列表都拉下来。
library;

import 'package:PiliPlus/http/fan.dart';
import 'package:PiliPlus/http/follow.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

const _pageSize = 50;
const _maxPages = 20;

Future<void> showWhitelistImportDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _WhitelistImportDialog(),
  );
}

class _WhitelistImportDialog extends StatefulWidget {
  const _WhitelistImportDialog();

  @override
  State<_WhitelistImportDialog> createState() => _WhitelistImportDialogState();
}

class _WhitelistImportDialogState extends State<_WhitelistImportDialog> {
  bool _fans = false;
  bool _loading = false;
  bool _importing = false;
  String? _error;
  Map<int, String>? _collected;

  Future<Map<int, String>> _fetch() async {
    final result = <int, String>{};
    final mid = Accounts.main.mid;
    for (var pn = 1; pn <= _maxPages; pn++) {
      final res = _fans
          ? await FanHttp.fans(vmid: mid, pn: pn, ps: _pageSize)
          : await FollowHttp.followings(vmid: mid, pn: pn, ps: _pageSize);
      final data = res.dataOrNull;
      if (data == null) {
        if (pn == 1) throw StateError(res.toString());
        break;
      }
      final list = data.list ?? const [];
      for (final item in list) {
        if (item.mid > 0) result[item.mid] = item.uname ?? '';
      }
      if (list.isEmpty) break;
      final total = data.total;
      if (total != null && total > 0 && result.length >= total) break;
    }
    return result;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _collected = null;
    });
    try {
      final result = await _fetch();
      if (!mounted) return;
      setState(() => _collected = result);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = '读取失败：$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _import() async {
    final collected = _collected;
    if (collected == null || collected.isEmpty) return;
    setState(() => _importing = true);
    try {
      final added = await FilterStore.exemptUids(collected);
      if (!mounted) return;
      Navigator.of(context).pop();
      SmartDialog.showToast(
        added == 0
            ? '这些人都已经在例外名单里了'
            : '已加入 $added 人，${collected.length - added} 人本来就在名单里',
      );
    } on Object catch (error) {
      if (mounted) setState(() => _error = '写入失败：$error');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _export() async {
    final text = FilterStore.exportExempts();
    if (text.isEmpty) {
      SmartDialog.showToast('例外名单还是空的');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    SmartDialog.showToast('已复制到剪贴板（UID,昵称，每行一个）');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final collected = _collected;
    return AlertDialog(
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints.tightFor(width: 390),
      title: const Text('从关注 / 粉丝导入例外'),
      content: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RadioListTile<bool>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: false,
                groupValue: _fans,
                onChanged: _loading
                    ? null
                    : (value) => setState(() {
                        _fans = value ?? false;
                        _collected = null;
                      }),
                title: const Text('我的关注'),
              ),
              RadioListTile<bool>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: true,
                groupValue: _fans,
                onChanged: _loading
                    ? null
                    : (value) => setState(() {
                        _fans = value ?? true;
                        _collected = null;
                      }),
                title: const Text('我的粉丝'),
              ),
              Text(
                '只读取 B 站名单，写进本地例外名单；不会改动 B 站数据。'
                '最多读取 ${_maxPages * _pageSize} 人。',
                style: TextStyle(fontSize: 12, color: theme.colorScheme.outline),
              ),
              const SizedBox(height: 12),
              if (_loading)
                const ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  title: Text('正在读取…'),
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
                ),
              if (collected != null)
                Text(
                  '读到 ${collected.length} 人'
                  '${collected.isEmpty ? '' : '，例如 ${collected.values.where((name) => name.isNotEmpty).take(3).join('、')}'}',
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _export,
          child: const Text('导出例外'),
        ),
        TextButton(
          onPressed: _loading ? null : _load,
          child: Text(collected == null ? '读取名单' : '重新读取'),
        ),
        FilledButton(
          onPressed: collected == null ||
                  collected.isEmpty ||
                  _loading ||
                  _importing
              ? null
              : _import,
          child: Text(_importing ? '导入中…' : '加入例外'),
        ),
      ],
    );
  }
}
