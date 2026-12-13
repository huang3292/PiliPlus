import 'dart:convert';

import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_log.dart';
import 'package:PiliPlus/utils/filter/filter_marks.dart';
import 'package:PiliPlus/utils/filter/filter_migration.dart';
import 'package:PiliPlus/utils/filter/filter_presets.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/hide_defaults.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/foundation.dart';

enum HideUndoResult { undone, onlyExemptRestored, blocked }

/// 一次「隐藏此人/本条」的可撤销事务。只记录受影响的规则，不恢复整份配置，
/// 避免撤销时把用户之后做的其它修改一起抹掉。
class HideTransaction {
  final FilterRule? previous;
  final FilterRule post;
  final bool created;
  final bool changed;
  final FilterExempt? previousExempt;
  final List<FilterExempt> exemptsAfter;
  final int revision;

  const HideTransaction({
    required this.previous,
    required this.post,
    required this.created,
    required this.changed,
    this.previousExempt,
    this.exemptsAfter = const [],
    required this.revision,
  });
}

/// 隐藏规则的读写入口：启动时加载、把旧数据一次性搬到当前版本，
/// 之后所有判定都走内存里的引擎。
abstract final class FilterStore {
  static FilterConfig _config = FilterConfig.empty;
  static FilterEngine _engine = FilterEngine(_config);
  static HideDefaults _defaults = HideDefaults.initial;

  /// 规则、例外、官方黑名单或显示设置一变就 +1；规则页和已渲染卡片/动态
  /// 靠它刷新，评论则在 build 时按 rpid 重算。
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static FilterEngine get engine => _engine;
  static FilterConfig get config => _config;
  static HideDefaults get defaults => _defaults;

  static List<FilterExempt> get activeExempts => _config.exempts
      .where((exempt) => exempt.matchesAccount(Accounts.main.mid))
      .toList(growable: false);

  static List<FilterExempt> get activeOfficialBlacklist {
    if (_config.officialAccountMid != Accounts.main.mid) return const [];
    return List.unmodifiable(_config.officialBlacklist);
  }

  static Set<int> get activeOfficialUids =>
      activeOfficialBlacklist.map((entry) => entry.uid).toSet();

  static Future<void> load() async {
    var legacyDefaultReset = false;
    try {
      legacyDefaultReset = await _loadDefaults();
    } on Object {
      _defaults = HideDefaults.initial;
    }
    try {
      _config = await _migrate();
    } on Object {
      _config = FilterConfig(
        warnings: const ['隐藏规则加载失败，已保留原始数据并按空规则启动'],
      );
    }
    if (legacyDefaultReset) {
      _config = _config.copyWith(
        warnings: [
          ..._config.warnings,
          '旧版默认隐藏方式已升级为默认全部范围；如需仅本条或当前范围，请在自定义隐藏中选择',
        ],
      );
    }
    _refresh();
    _logConfig('启动加载');
  }

  static Future<bool> _loadDefaults() async {
    final raw = GStorage.setting.get(
      SettingBoxKey.hideDefaults,
      defaultValue: '',
    );
    if (raw is! String || raw.trim().isEmpty) {
      _defaults = HideDefaults.initial;
      final legacyMode = GStorage.setting.get(
        SettingBoxKey.hideDefaultMode,
      );
      if (legacyMode == 'item' || legacyMode == 'current') {
        await saveDefaults(HideDefaults.initial);
        return true;
      }
      return false;
    }
    try {
      final decoded = _tryJson(raw);
      _defaults = decoded is Map
          ? HideDefaults.fromJson(decoded)
          : HideDefaults.initial;
    } on Object {
      _defaults = HideDefaults.initial;
    }
    return false;
  }

  static Future<void> saveDefaults(HideDefaults defaults) async {
    await GStorage.setting.put(
      SettingBoxKey.hideDefaults,
      jsonEncode(defaults),
    );
    _defaults = defaults;
  }

  /// 迁移过程中丢掉/改写的东西，界面上要能让用户看见。
  static List<String> get notes => _config.warnings;

  static Future<void> save(FilterConfig config) async {
    await GStorage.setting.put(SettingBoxKey.filterRules, jsonEncode(config));
    _config = config;
    _refresh();
    _logConfig('保存');
  }

  /// 规则库变化后打一条摘要。回答的是「我明明改了规则，怎么没生效」——
  /// 先看这行里的条数和启用数对不对，能区分「没读进来」和「读进来但没命中」。
  static void _logConfig(String scene) {
    if (!FilterLog.enabled) return;
    final enabled = _config.rules.where((rule) => rule.enabled).length;
    final actions = [
      FilterTarget.video,
      FilterTarget.dyn,
      FilterTarget.reply,
    ].map((target) => '${target.label}=${_config.actionFor(target).label}');
    FilterLog.event(
      '规则',
      '$scene：共 ${_config.rules.length} 条，启用 $enabled 条；'
          '${actions.join('，')}；'
          'B 站名单跟随 ${_config.officialTargets.length} 个范围，'
          '本地名单 ${_config.localTargets.length} 个范围',
    );
  }

  static void _refresh() {
    _engine = FilterEngine(_config);
    FilterMarks.clear();
    revision.value++;
  }

  /// 读旧数据 → 当前版本。任何一份原始字符串在改写前都先备份一份。
  static Future<FilterConfig> _migrate() async {
    final raw = GStorage.setting.get(
      SettingBoxKey.filterRules,
      defaultValue: '',
    );
    var config = FilterConfig.empty;
    var changed = false;
    var persistAllowed = true;
    Future<void> backup(
      String key,
      Object? value, {
      bool overwrite = false,
    }) async {
      if (!await _backup(key, value, overwrite: overwrite)) {
        persistAllowed = false;
      }
    }

    if (raw is! String) {
      await backup(SettingBoxKey.filterRulesBackup, raw, overwrite: true);
      config = FilterConfig(
        warnings: const ['保存下来的规则格式损坏，已备份后按空规则处理'],
      );
      changed = true;
    } else if (raw.trim().isNotEmpty) {
      try {
        final decoded = _tryJson(raw);
        if (decoded is! Map) {
          await backup(SettingBoxKey.filterRulesBackup, raw, overwrite: true);
          config = FilterConfig(
            warnings: const ['保存下来的规则读不出来，已备份成原始内容后按空规则处理'],
          );
          changed = true;
        } else {
          final version = decoded['version'] is int
              ? decoded['version'] as int
              : 1;
          if (version < FilterConfig.currentVersion) {
            await backup(
              SettingBoxKey.filterRulesBackup,
              raw,
              overwrite: true,
            );
            if (version <= 1) {
              config =
                  FilterMigration.v1(decoded) ??
                  FilterConfig(
                    warnings: const ['旧规则迁移失败，原始内容已备份，按空规则处理'],
                  );
            } else {
              config = FilterConfig.fromJson(
                decoded,
              ).copyWith(version: FilterConfig.currentVersion);
            }
            changed = true;
          } else {
            config = FilterConfig.fromJson(decoded);
            if (config.warnings.isNotEmpty) {
              await backup(
                SettingBoxKey.filterRulesBackup,
                raw,
                overwrite: true,
              );
            }
          }
        }
      } on Object {
        await backup(SettingBoxKey.filterRulesBackup, raw, overwrite: true);
        config = FilterConfig(
          warnings: const ['保存下来的规则解析失败，已备份成原始内容后按空规则处理'],
        );
        changed = true;
      }
    }
    final legacyValues = <String, String>{
      for (final key in FilterMigration.legacyKeys)
        key: switch (GStorage.setting.get(key, defaultValue: '')) {
          final String value => value,
          _ => '',
        },
    };
    final legacy = FilterMigration.mergeLegacy(config, legacyValues);
    if (legacy.changed &&
        legacyValues.values.any((value) => value.isNotEmpty)) {
      await backup(
        SettingBoxKey.filterRulesLegacyBackup,
        jsonEncode(legacyValues),
      );
    }
    config = legacy.config;
    changed = changed || legacy.changed;

    // 旧版三个评论开关现在由内置预设接管，中间版本（把开关补成 legacy 规则）
    // 留下的副本要清掉，否则同一个判定会在列表里出现两条、其中一条还能删。
    final cleaned = FilterMigration.dropMigratedToggles(config);
    if (cleaned.dropped > 0) {
      FilterLog.event(
        '预设',
        '清掉 ${cleaned.dropped} 条旧版评论开关遗留的等价规则，已并入内置预设',
      );
    }
    config = cleaned.config;
    changed = changed || cleaned.changed;

    if (!persistAllowed) {
      config = config.copyWith(
        warnings: [
          ...config.warnings,
          '设置备份失败，原始数据未覆盖；本次迁移只在内存生效',
        ],
      );
    } else if (changed &&
        !await _tryPut(SettingBoxKey.filterRules, jsonEncode(config))) {
      config = config.copyWith(
        warnings: [...config.warnings, '设置写入失败，本次迁移只在内存生效'],
      );
    }
    config = await _migratePresets(config);
    return config;
  }

  /// 作者原有分散隐藏项 → 内置预设。
  ///
  /// 只在首次升级时读旧开关决定默认状态，之后完全以用户改过的状态为准，
  /// 避免每次启动都把用户关掉的预设重新打开。
  static Map<int, bool> _readPresetStates() {    final raw = GStorage.setting.get(FilterPresets.stateKey);
    final states = <int, bool>{};
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map;
        for (final entry in decoded.entries) {
          final id = entry.key is int
              ? entry.key as int
              : int.tryParse('${entry.key}');
          if (id != null && entry.value is bool) {
            states[id] = entry.value as bool;
          }
        }
      } on Object {
        // 状态读坏就当首次迁移，下面会用旧设置重建。
      }
    }
    return states;
  }

  static List<FilterRule> _buildPresetRules({
    required Map<int, bool> states,
    required bool readLegacy,
  }) {
    return [
      for (final preset in FilterPresets.all)
        FilterPresets.ruleFor(
          preset,
          legacyValue: readLegacy ? GStorage.setting.get(preset.legacyKey) : null,
          enabled: states[preset.id] ?? false,
        ),
    ];
  }

  static Future<FilterConfig> _migratePresets(FilterConfig config) async {
    final migrated = GStorage.setting.get(FilterPresets.migratedKey) == true;
    final states = _readPresetStates();

    if (!migrated) {
      for (final preset in FilterPresets.all) {
        final legacy = GStorage.setting.get(preset.legacyKey);
        states[preset.id] = FilterPresets.wasEnabled(preset, legacy);
      }
      await _tryPut(FilterPresets.migratedKey, true);
      await _tryPut(FilterPresets.stateKey, jsonEncode(states));
    }

    final rules = _buildPresetRules(states: states, readLegacy: !migrated);
    FilterLog.event('预设', '内置预设 ${rules.length} 条，启用 '
        '${rules.where((rule) => rule.enabled).length} 条');
    return config.copyWith(presetRules: rules);
  }

  /// 用户切换预设开关。只改状态表，不动 filterRules。
  static Future<void> setPresetEnabled(int id, bool enabled) async {
    final states = _readPresetStates();
    states[id] = enabled;
    await _tryPut(FilterPresets.stateKey, jsonEncode(states));
    await _tryPut(FilterPresets.migratedKey, true);
    _config = _config.copyWith(
      presetRules: _buildPresetRules(states: states, readLegacy: false),
    );
    _refresh();
  }

  static Future<bool> _tryPut(String key, Object? value) async {
    try {
      await GStorage.setting.put(key, value);
      return true;
    } on Object {
      return false;
    }
  }

  static Future<bool> _backup(
    String key,
    Object? value, {
    required bool overwrite,
  }) async {
    try {
      final existing = GStorage.setting.get(key, defaultValue: '');
      if (!overwrite) {
        if (existing is String && existing.isNotEmpty) return true;
        if (existing != null && existing is! String) return false;
      }
      await GStorage.setting.put(key, value);
      return true;
    } on Object {
      return false;
    }
  }

  static int nextId([List<FilterRule>? rules]) {
    var max = 0;
    for (final rule in rules ?? _config.rules) {
      if (rule.id > max) max = rule.id;
    }
    for (final exempt in _config.exempts) {
      if (exempt.id > max) max = exempt.id;
    }
    for (final entry in _config.officialBlacklist) {
      if (entry.id > max) max = entry.id;
    }
    return max + 1;
  }

  static int _nextExemptId() {
    var max = 0;
    for (final exempt in _config.exempts) {
      if (exempt.id > max) max = exempt.id;
    }
    return max + 1;
  }

  static Object? _tryJson(String source) {
    try {
      return jsonDecode(source);
    } on FormatException {
      return null;
    }
  }

  // ---------------------------------------------------------------- 规则

  static Future<void> upsert(FilterRule rule) async {
    final rules = [..._config.rules];
    final index = rules.indexWhere((item) => item.id == rule.id);
    if (index < 0) {
      rules.add(rule);
    } else {
      rules[index] = rule;
    }
    await save(_config.copyWith(rules: rules));
  }

  static Future<void> remove(FilterRule rule) async {
    await save(
      _config.copyWith(rules: [..._config.rules]..remove(rule)),
    );
  }

  static Future<void> toggle(FilterRule rule, bool enabled) async {
    final rules = [..._config.rules];
    final index = rules.indexWhere((item) => item.id == rule.id);
    if (index < 0) return;
    final old = rules[index];
    rules[index] = FilterRule(
      id: old.id,
      enabled: enabled,
      targets: old.targets,
      conditions: old.conditions,
      action: old.action,
      source: old.source,
      videoContexts: old.videoContexts,
      dynamicContexts: old.dynamicContexts,
      priority: old.priority,
    );
    await save(_config.copyWith(rules: rules));
  }

  static Future<void> setAction(
    FilterTarget target,
    FilterAction? action,
  ) async {
    final display = {..._config.display};
    if (action == null || action == target.defaultAction) {
      display.remove(target);
    } else {
      display[target] = action;
    }
    await save(_config.copyWith(display: display));
  }

  /// B 站黑名单镜像作用在哪些范围上（视频 / 评论 / 动态）。
  static Future<void> setOfficialTargets(Set<FilterTarget> targets) async {
    final next = <FilterTarget>{
      for (final target in FilterTarget.values)
        if (targets.contains(target)) target,
    };
    await save(_config.copyWith(officialTargets: next));
  }

  /// 应用本地黑名单作用在哪些范围上。
  static Future<void> setLocalTargets(Set<FilterTarget> targets) async {
    final next = <FilterTarget>{
      for (final target in FilterTarget.values)
        if (targets.contains(target)) target,
    };
    await save(_config.copyWith(localTargets: next));
  }

  /// 条目上的「隐藏此人」：同一个 uid 可以只隐藏评论，也可以一起隐藏视频和动态。
  static Future<HideTransaction> blockUid(
    int uid,
    Set<FilterTarget> targets, {
    String name = '',
    FilterAction? action,
    Set<VideoContext>? videoContexts,
    Set<DynamicContext>? dynamicContexts,
  }) async {
    if (uid <= 0 || targets.isEmpty) throw ArgumentError('UID 和范围不能为空');
    final rules = [..._config.rules];
    final index = rules.indexWhere(
      (rule) =>
          rule.source == FilterSource.local &&
          rule.conditions.length == 1 &&
          rule.conditions.first.field == FilterField.uid &&
          rule.conditions.first.op == FilterOp.equals &&
          rule.conditions.first.values.first == '$uid',
    );
    final previous = index < 0 ? null : rules[index];
    final previousExempt = exemptOf(uid);
    final created = previous == null;
    final post = created
        ? FilterRule(
            id: nextId(rules),
            targets: {...targets},
            source: FilterSource.local,
            conditions: [
              FilterCondition(
                field: FilterField.uid,
                op: FilterOp.equals,
                values: ['$uid'],
              ),
            ],
            action: action,
            videoContexts: videoContexts,
            dynamicContexts: dynamicContexts,
          )
        : FilterRule(
            id: previous.id,
            enabled: true,
            targets: {...previous.targets, ...targets},
            conditions: previous.conditions,
            action: action ?? previous.action,
            source: previous.source,
            videoContexts: previous.targets.contains(FilterTarget.video)
                ? _mergeContexts(previous.videoContexts, videoContexts)
                : videoContexts,
            dynamicContexts: previous.targets.contains(FilterTarget.dyn)
                ? _mergeContexts(previous.dynamicContexts, dynamicContexts)
                : dynamicContexts,
            priority: previous.priority,
          );
    final changed = previous == null || !_sameRule(previous, post);
    if (created) {
      rules.add(post);
      await save(_config.copyWith(rules: rules));
    } else if (!_sameRule(previous, post)) {
      rules[index] = post;
      await save(_config.copyWith(rules: rules));
    }
    if (name.isNotEmpty) {
      // 只为了以后看得懂这条规则是谁，匹配仍然只认 UID。
      await _rememberName(uid, name);
    }
    FilterLog.event(
      '操作',
      '${created ? '新建' : changed ? '更新' : '没变化，规则已是最新'}'
          '隐藏此人 规则#${post.id}：uid=$uid'
          '${name.isEmpty ? '' : '（$name）'}，'
          '范围 ${targets.map((target) => target.label).join('/')}，'
          '${videoContexts == null ? '视频场景不限' : '视频场景 ${videoContexts.map((e) => e.label).join('/')}'}，'
          '动作 ${action?.label ?? '按各范围默认'}',
    );
    return HideTransaction(
      previous: previous,
      post: post,
      created: created,
      changed: changed,
      previousExempt: previousExempt,
      exemptsAfter: [..._config.exempts],
      revision: revision.value,
    );
  }

  /// 「仅隐藏本条」：评论用 rpid、视频用 avid、动态用 dynId。
  static Future<HideTransaction> blockItem(
    FilterTarget target,
    int itemId, {
    int? uid,
    FilterAction? action,
    Set<VideoContext>? videoContexts,
    Set<DynamicContext>? dynamicContexts,
  }) async {
    if (itemId <= 0) throw ArgumentError.value(itemId, 'itemId');
    final post = FilterRule(
      id: nextId(),
      targets: {target},
      source: FilterSource.local,
      conditions: [
        FilterCondition(
          field: FilterField.itemId,
          op: FilterOp.equals,
          values: ['$itemId'],
        ),
        if (uid != null && uid > 0)
          FilterCondition(
            field: FilterField.uid,
            op: FilterOp.equals,
            values: ['$uid'],
          ),
      ],
      action: action,
      videoContexts: videoContexts,
      dynamicContexts: dynamicContexts,
    );
    await save(_config.copyWith(rules: [..._config.rules, post]));
    FilterLog.event(
      '操作',
      '新建「仅隐藏本条」规则#${post.id}：'
          '${target.label} id=$itemId'
          '${uid == null || uid <= 0 ? '，不绑 UID' : '，uid=$uid'}',
    );
    return HideTransaction(
      previous: null,
      post: post,
      created: true,
      changed: true,
      exemptsAfter: [..._config.exempts],
      revision: revision.value,
    );
  }

  /// 只撤销这一次动作；期间规则被改过就拒绝规则回滚，但若例外名单没被
  /// 后续动过，仍会把这次移除的例外单独恢复，避免悄悄少一个放行入口。
  static Future<HideUndoResult> undoHide(HideTransaction transaction) async {
    final rules = [..._config.rules];
    final index = rules.indexWhere((rule) => rule.id == transaction.post.id);
    var ruleUndone = false;
    if (revision.value == transaction.revision) {
      if (transaction.created) {
        if (index < 0 || _sameRule(rules[index], transaction.post)) {
          if (index >= 0) rules.removeAt(index);
          ruleUndone = true;
        }
      } else {
        final previous = transaction.previous;
        if (previous != null &&
            index >= 0 &&
            _sameRule(rules[index], transaction.post)) {
          rules[index] = previous;
          ruleUndone = true;
        }
      }
    }

    final exempt = transaction.previousExempt;
    final exemptRestored =
        exempt != null &&
        !isExempt(exempt.uid) &&
        _sameExempts(_config.exempts, transaction.exemptsAfter);
    if (ruleUndone) await save(_config.copyWith(rules: rules));
    if (exemptRestored) {
      await save(
        _config.copyWith(exempts: [..._config.exempts, exempt]),
      );
    }
    if (ruleUndone) return HideUndoResult.undone;
    return exemptRestored
        ? HideUndoResult.onlyExemptRestored
        : HideUndoResult.blocked;
  }

  static bool _sameExempts(List<FilterExempt> a, List<FilterExempt> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].uid != b[i].uid ||
          a[i].name != b[i].name ||
          a[i].accountMid != b[i].accountMid) {
        return false;
      }
    }
    return true;
  }

  static Set<T>? _mergeContexts<T>(Set<T>? previous, Set<T>? next) {
    if (previous == null) return null;
    if (next == null) return {...previous};
    return {...previous, ...next};
  }

  static bool _sameContexts<T>(Set<T>? a, Set<T>? b) {
    if (a == null || b == null) return a == b;
    return a.length == b.length && a.containsAll(b);
  }

  static bool _sameRule(FilterRule a, FilterRule b) {
    if (a.id != b.id ||
        a.enabled != b.enabled ||
        a.action != b.action ||
        a.source != b.source ||
        a.priority != b.priority ||
        a.targets.length != b.targets.length ||
        !a.targets.containsAll(b.targets) ||
        a.conditions.length != b.conditions.length ||
        !_sameContexts(a.videoContexts, b.videoContexts) ||
        !_sameContexts(a.dynamicContexts, b.dynamicContexts)) {
      return false;
    }
    for (var i = 0; i < a.conditions.length; i++) {
      final x = a.conditions[i];
      final y = b.conditions[i];
      if (x.field != y.field ||
          x.op != y.op ||
          x.caseSensitive != y.caseSensitive ||
          x.matchOrig != y.matchOrig ||
          x.values.length != y.values.length) {
        return false;
      }
      for (var j = 0; j < x.values.length; j++) {
        if (x.values[j] != y.values[j]) return false;
      }
    }
    return true;
  }

  // ---------------------------------------------------------------- 官方黑名单

  /// 只把远端黑名单新增到当前账号的官方镜像，不删除任何已有条目。
  static Future<int> applyRemoteBlacklist(
    Map<int, String> entries, {
    required int accountMid,
  }) async {
    if (accountMid <= 0) throw ArgumentError.value(accountMid, 'accountMid');
    if (accountMid != Accounts.main.mid) {
      throw StateError('只能同步当前账号的官方黑名单镜像');
    }
    final known = _config.officialAccountMid == accountMid
        ? activeOfficialUids
        : <int>{};
    final additions = <int, String>{
      for (final entry in entries.entries)
        if (entry.key > 0 && !known.contains(entry.key)) entry.key: entry.value,
    };
    await addOfficialBlacklists(additions, accountMid: accountMid);
    return additions.length;
  }

  static Future<void> addOfficialBlacklist(
    int uid, {
    String name = '',
    int? accountMid,
  }) => addOfficialBlacklists({uid: name}, accountMid: accountMid);

  static Future<void> addOfficialBlacklists(
    Map<int, String> entries, {
    int? accountMid,
    bool replace = false,
  }) async {
    final account = accountMid ?? _config.officialAccountMid;
    final reset =
        replace ||
        (accountMid != null && accountMid != _config.officialAccountMid);
    final merged = reset ? <FilterExempt>[] : [..._config.officialBlacklist];
    final known = merged.map((entry) => entry.uid).toSet();
    var changed = reset;
    var id = nextId();
    for (final entry in entries.entries) {
      if (entry.key <= 0 || !known.add(entry.key)) continue;
      merged.add(FilterExempt(id: id++, uid: entry.key, name: entry.value));
      changed = true;
    }
    if (!changed && account == _config.officialAccountMid) return;
    await save(
      _config.copyWith(
        officialBlacklist: merged,
        officialAccountMid: account,
      ),
    );
  }

  static Future<void> removeOfficialBlacklist(int uid) async {
    final merged = [..._config.officialBlacklist];
    final before = merged.length;
    merged.removeWhere((entry) => entry.uid == uid);
    if (merged.length == before) return;
    await save(_config.copyWith(officialBlacklist: merged));
  }

  // ---------------------------------------------------------------- 例外

  static bool isExempt(int uid) => _config.exempts.any(
    (exempt) => exempt.uid == uid && exempt.matchesAccount(Accounts.main.mid),
  );

  static FilterExempt? exemptOf(int uid) {
    for (final exempt in _config.exempts) {
      if (exempt.uid == uid && exempt.matchesAccount(Accounts.main.mid)) {
        return exempt;
      }
    }
    return null;
  }

  static Future<void> exemptUid(int uid, {String name = ''}) async {
    if (isExempt(uid)) return;
    await save(
      _config.copyWith(
        exempts: [
          ..._config.exempts,
          FilterExempt(
            id: _nextExemptId(),
            uid: uid,
            name: name,
            accountMid: Accounts.main.mid,
          ),
        ],
      ),
    );
  }

  /// 批量加入例外（关注/粉丝导入用），已经存在的跳过。
  /// 返回真正新增的人数。
  static Future<int> exemptUids(Map<int, String> entries) async {
    final existing = _config.exempts
        .where((exempt) => exempt.matchesAccount(Accounts.main.mid))
        .map((exempt) => exempt.uid)
        .toSet();
    final merged = [..._config.exempts];
    var id = _nextExemptId();
    var added = 0;
    for (final entry in entries.entries) {
      if (entry.key <= 0 || !existing.add(entry.key)) continue;
      merged.add(
        FilterExempt(
          id: id++,
          uid: entry.key,
          name: entry.value,
          accountMid: Accounts.main.mid,
        ),
      );
      added++;
    }
    if (added > 0) await save(_config.copyWith(exempts: merged));
    return added;
  }

  /// 例外名单导出成「UID,昵称」的文本，方便备份或对比。
  static String exportExempts() => _config.exempts
      .where((exempt) => exempt.matchesAccount(Accounts.main.mid))
      .map((exempt) => '${exempt.uid},${exempt.name}')
      .join('\n');

  static Future<void> removeExempt(int uid) async {
    await save(
      _config.copyWith(
        exempts: [..._config.exempts]
          ..removeWhere(
            (exempt) =>
                exempt.uid == uid && exempt.matchesAccount(Accounts.main.mid),
          ),
      ),
    );
  }

  /// 例外名单里只存了 UID 时，从条目操作进来顺手补个名字方便辨认。
  static Future<void> _rememberName(int uid, String name) async {
    final exempts = [..._config.exempts];
    var changed = false;
    for (var i = 0; i < exempts.length; i++) {
      if (exempts[i].uid == uid &&
          exempts[i].name.isEmpty &&
          exempts[i].matchesAccount(Accounts.main.mid)) {
        exempts[i] = FilterExempt(
          id: exempts[i].id,
          uid: uid,
          name: name,
          accountMid: exempts[i].accountMid,
        );
        changed = true;
      }
    }
    if (changed) await save(_config.copyWith(exempts: exempts));
  }
}
