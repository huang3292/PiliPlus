import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/http/black.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/filter/blacklist_sync.dart';
import 'package:PiliPlus/utils/filter/filter_store.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

class BlacklistSyncPage extends StatefulWidget {
  const BlacklistSyncPage({super.key});

  @override
  State<BlacklistSyncPage> createState() => _BlacklistSyncPageState();
}

class _BlacklistSyncPageState extends State<BlacklistSyncPage> {
  BlacklistSyncMode _mode = BlacklistSyncMode.bidirectional;
  Map<int, String> _remote = {};
  BlacklistSyncPlan? _plan;
  BlacklistSyncResult? _result;
  CancelToken? _previewToken;
  bool _loading = false;
  bool _running = false;
  bool _cancelled = false;
  int _completed = 0;
  int _total = 0;
  int? _accountMid;
  String? _error;
  String? _stopReason;

  bool get _loggedIn => Accounts.main.isLogin;

  bool get _sameAccount => _accountMid == Accounts.main.mid;

  bool get _canStart =>
      _loggedIn &&
      _sameAccount &&
      !_loading &&
      !_running &&
      _plan != null &&
      !_plan!.isEmpty;

  bool get _canChangeMode =>
      _loggedIn && _sameAccount && !_loading && !_running && _plan != null;

  @override
  void initState() {
    super.initState();
    _preview();
  }

  @override
  void dispose() {
    _previewToken?.cancel();
    super.dispose();
  }

  Future<void> _preview() async {
    if (!_loggedIn) return;
    final accountMid = Accounts.main.mid;
    final token = CancelToken();
    _previewToken?.cancel();
    _previewToken = token;
    setState(() {
      _loading = true;
      _error = null;
      _stopReason = null;
      _plan = null;
      _result = null;
    });
    try {
      final result = await BlackHttp.blackListAll(cancelToken: token);
      if (!mounted || token.isCancelled) return;
      if (Accounts.main.mid != accountMid) {
        setState(() => _error = '账号已切换，请刷新预览后重试');
        return;
      }
      if (result case Success(:final response)) {
        setState(() {
          _remote = Map.of(response);
          _accountMid = accountMid;
          _rebuildPlan();
        });
      } else {
        setState(() => _error = result.toString());
      }
    } on Object catch (error) {
      if (mounted && !token.isCancelled) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted && identical(_previewToken, token)) {
        setState(() => _loading = false);
      }
    }
  }

  void _rebuildPlan() {
    _plan = BlacklistSyncPlan.diff(
      remote: _remote,
      officialUids: FilterStore.activeOfficialUids,
      localRules: FilterStore.config.rules,
      exemptUids: FilterStore.activeExempts.map((entry) => entry.uid),
      mode: _mode,
    );
  }

  void _changeMode(BlacklistSyncMode? mode) {
    if (mode == null ||
        _running ||
        _loading ||
        _plan == null ||
        !_sameAccount) {
      return;
    }
    setState(() {
      _mode = mode;
      _result = null;
      _error = null;
      _rebuildPlan();
    });
  }

  Future<bool> _confirmPush(int count, {bool retry = false}) {
    return showConfirmDialog(
      context: context,
      title: Text(retry ? '确认重试失败项？' : '确认推送到 B 站？'),
      content: Text(
        '将把 $count 个 UID 加入当前账号的 B 站黑名单。\n\n'
        'B站拉黑为全局，不限本地范围',
      ),
    );
  }

  Future<void> _confirmAndRun() async {
    final plan = _plan;
    if (!_canStart || plan == null) return;
    if (plan.toRemote.isNotEmpty &&
        !await _confirmPush(plan.toRemote.length)) {
      return;
    }
    if (!mounted) return;
    await _run(plan);
  }

  Future<void> _retry() async {
    final result = _result;
    if (!_loggedIn || _running || result == null || result.failures.isEmpty) {
      return;
    }
    final retryPlan = BlacklistSyncPlan(
      toLocal: [
        for (final failure in result.failures)
          if (failure.direction == BlacklistSyncDirection.bToLocal)
            failure.entry,
      ],
      toRemote: [
        for (final failure in result.failures)
          if (failure.direction == BlacklistSyncDirection.localToB)
            failure.entry,
      ],
    );
    if (retryPlan.toRemote.isNotEmpty &&
        !await _confirmPush(retryPlan.toRemote.length, retry: true)) {
      return;
    }
    if (!mounted) return;
    await _run(retryPlan);
  }

  Future<void> _run(BlacklistSyncPlan plan) async {
    if (!_loggedIn) {
      setState(() => _error = '账号未登录，无法同步 B 站黑名单');
      return;
    }
    final accountMid = Accounts.main.mid;
    if (_accountMid != null && _accountMid != accountMid) {
      setState(() => _error = '账号已切换，请刷新预览后重试');
      return;
    }
    setState(() {
      _running = true;
      _cancelled = false;
      _completed = 0;
      _total = plan.toLocal.length + plan.toRemote.length;
      _result = null;
      _error = null;
      _stopReason = null;
    });
    try {
      final result = await runBlacklistSync(
        plan: plan,
        applyRemote: (entries) => FilterStore.applyRemoteBlacklist(
          {for (final entry in entries) entry.uid: entry.name},
          accountMid: accountMid,
        ),
        pushRemote: (entry) async {
          final response = await VideoHttp.relationMod(
            mid: entry.uid,
            act: 5,
            reSrc: 11,
          );
          if (response.isSuccess) return null;
          final message = response.toString().trim();
          return message.isEmpty ? '接口返回错误' : message;
        },
        isCancelled: () => _cancelled || Accounts.main.mid != accountMid,
        isFatalError: _isFatalError,
        onProgress: (completed, total) {
          if (mounted) {
            setState(() {
              _completed = completed;
              _total = total;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        for (final entry in result.pushedToB) {
          _remote.putIfAbsent(entry.uid, () => entry.name);
        }
        if (Accounts.main.mid != accountMid) {
          _stopReason = '账号已切换，已停止同步';
          _plan = null;
          _remote = {};
        } else {
          if (result.cancelled) _stopReason = '已取消，已保留成功结果';
          _rebuildPlan();
        }
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = '同步失败：$error');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  bool _isFatalError(String message) {
    final text = message.toLowerCase();
    const keywords = [
      '风控',
      '接口错误',
      '接口异常',
      '接口返回错误',
      '网络',
      '请求失败',
      '系统错误',
      '频繁',
      '-352',
      '-412',
    ];
    return keywords.any(text.contains);
  }

  void _cancel() {
    if (_loading) _previewToken?.cancel();
    if (_running) _cancelled = true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleScaffold(
      appBar: AppBar(title: const Text('名单同步')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (_loading || _running)
              LinearProgressIndicator(
                value: _running && _total > 0 ? _completed / _total : null,
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  if (!_loggedIn)
                    _notice(
                      theme,
                      '账号未登录',
                      '读取和推送 B 站黑名单都需要登录，B 站操作已禁用。',
                    ),
                  _modeSelector(theme),
                  if (_loading)
                    ListTile(
                      leading: const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      title: const Text('正在读取 B 站黑名单…'),
                    ),
                  if (_error != null)
                    _notice(theme, '预览或同步未完成', _error!),
                  if (_plan != null) ...[
                    Text(
                      'B 站黑名单 ${_remote.length} 个 · '
                      '当前账号官方镜像 ${FilterStore.activeOfficialBlacklist.length} 个',
                      style: theme.textTheme.bodySmall,
                    ),
                    _previewSection(
                      '将加入本地',
                      _plan!.toLocal,
                      '只增不删，不会删除本地规则或例外名单。',
                    ),
                    _previewSection(
                      '将推送 B 站',
                      _plan!.toRemote,
                      '仅推送已启用、单条件 UID 等于的明确本地隐藏规则；冲突项已跳过。',
                    ),
                    _previewSection(
                      '白名单冲突',
                      _plan!.conflicts,
                      '白名单优先；推送到 B 站的冲突项会跳过，不会自动解除 B 站拉黑。',
                    ),
                  ],
                  if (_running)
                    ListTile(
                      title: Text('正在同步 $_completed / $_total'),
                      subtitle: const Text('可随时取消，已完成的结果会保留。'),
                    ),
                  if (_stopReason != null)
                    ListTile(title: Text(_stopReason!)),
                  if (_result != null) _resultCard(theme, _result!),
                ],
              ),
            ),
            _actions(),
          ],
        ),
      ),
    );
  }

  Widget _modeSelector(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('同步方向', style: theme.textTheme.titleMedium),
        for (final mode in BlacklistSyncMode.values)
          RadioListTile<BlacklistSyncMode>(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(mode.label),
            subtitle: Text(
              switch (mode) {
                BlacklistSyncMode.bToLocal => '把 B 站黑名单新增到本地官方镜像',
                BlacklistSyncMode.localToB => '把明确本地隐藏 UID 推送到 B 站',
                BlacklistSyncMode.bidirectional => '先 B 站 → 本地，再本地 → B 站',
              },
            ),
            value: mode,
            groupValue: _mode,
            onChanged: _canChangeMode ? _changeMode : null,
          ),
        const Divider(),
      ],
    );
  }

  Widget _previewSection(
    String title,
    List<BlacklistSyncEntry> entries,
    String note,
  ) {
    return ExpansionTile(
      initiallyExpanded: entries.length <= 3,
      title: Text('$title（${entries.length}）'),
      subtitle: Text(note),
      children: [
        if (entries.isEmpty)
          const ListTile(dense: true, title: Text('无'))
        else
          for (final entry in entries)
            ListTile(
              dense: true,
              title: Text(entry.label),
              subtitle: Text('UID ${entry.uid}'),
            ),
      ],
    );
  }

  Widget _notice(ThemeData theme, String title, String message) {
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: ListTile(
        title: Text(title),
        subtitle: Text(message),
      ),
    );
  }

  Widget _resultCard(ThemeData theme, BlacklistSyncResult result) {
    final failures = result.failures;
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(
              result.cancelled
                  ? '同步已取消'
                  : result.succeeded
                  ? '同步完成'
                  : '同步结束，部分失败',
            ),
            subtitle: Text(
              '加入本地 ${result.addedToLocal.length} 个；'
              '推送 B 站 ${result.pushedToB.length} 个；'
              '失败 ${failures.length} 个',
            ),
          ),
          for (final failure in failures)
            ListTile(
              dense: true,
              title: Text(failure.entry.label),
              subtitle: Text('${failure.direction.label}：${failure.message}'),
            ),
          if (failures.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TextButton.icon(
                onPressed: _loggedIn && !_running ? _retry : null,
                icon: const Icon(Icons.refresh),
                label: const Text('重试失败项'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _actions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          if (_loading || _running)
            TextButton.icon(
              onPressed: _cancel,
              icon: const Icon(Icons.close),
              label: const Text('取消'),
            )
          else ...[
            TextButton.icon(
              onPressed: _loggedIn ? _preview : null,
              icon: const Icon(Icons.refresh),
              label: const Text('刷新预览'),
            ),
            const Spacer(),
            FilledButton(
              onPressed: _canStart ? _confirmAndRun : null,
              child: const Text('开始同步'),
            ),
          ],
        ],
      ),
    );
  }
}
