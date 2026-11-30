import 'dart:convert';

import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:PiliPlus/utils/filter/hide_defaults.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('初始默认配置符合直觉', () {
    expect(HideDefaults.initial.targets, {
      FilterTarget.reply,
      FilterTarget.video,
      FilterTarget.dyn,
    });
    expect(HideDefaults.initial.action, FilterAction.collapse);
    expect(HideDefaults.initial.videoContexts, {
      VideoContext.recommend,
      VideoContext.hot,
    });
    expect(HideDefaults.initial.dynamicContexts, {
      DynamicContext.main,
      DynamicContext.repost,
    });
  });

  test('默认配置能序列化和恢复', () {
    final decoded = HideDefaults.fromJson(
      jsonDecode(jsonEncode(HideDefaults.initial)) as Map,
    );
    expect(decoded.targets, HideDefaults.initial.targets);
    expect(decoded.action, HideDefaults.initial.action);
    expect(decoded.videoContexts, HideDefaults.initial.videoContexts);
    expect(decoded.dynamicContexts, HideDefaults.initial.dynamicContexts);
  });

  test('损坏或缺字段时回退到初始默认', () {
    final decoded = HideDefaults.fromJson({'action': 'nope'});
    expect(decoded.targets, HideDefaults.initial.targets);
    expect(decoded.action, HideDefaults.initial.action);
    expect(decoded.videoContexts, HideDefaults.initial.videoContexts);
    expect(decoded.dynamicContexts, HideDefaults.initial.dynamicContexts);
  });

  test('范围包含视频但场景损坏时回退到初始场景', () {
    final decoded = HideDefaults.fromJson({
      'targets': ['video'],
      'action': 'collapse',
      'videoContexts': ['nope'],
    });
    expect(decoded.videoContexts, HideDefaults.initial.videoContexts);
  });
}
