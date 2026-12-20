import 'package:PiliPlus/utils/uid_hide/uid_hide_rule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeUid', () {
    test('null returns empty string', () {
      expect(UidHideRule.normalizeUid(null), '');
    });

    test('invalid input returns empty string', () {
      expect(UidHideRule.normalizeUid('abc'), '');
      expect(UidHideRule.normalizeUid(12.5), '');
    });

    test('strips leading zeros', () {
      expect(UidHideRule.normalizeUid('000123'), '123');
    });

    test('zero becomes empty string', () {
      expect(UidHideRule.normalizeUid('0'), '');
    });
  });

  group('normalizeLength', () {
    test('valid length 16 returns 16', () {
      expect(UidHideRule.normalizeLength('16'), '16');
    });

    test('invalid lengths return empty string', () {
      expect(UidHideRule.normalizeLength('0'), '');
      expect(UidHideRule.normalizeLength('21'), '');
      expect(UidHideRule.normalizeLength('abc'), '');
    });
  });

  group('match', () {
    test('equals has priority over length', () {
      final set = UidHideRuleSet(
        rules: [
          UidHideRule(
            matchType: UidHideMatchType.length,
            value: '16',
            scene: UidHideScene.reply,
            action: UidHideAction.mask,
          ),
          UidHideRule(
            matchType: UidHideMatchType.equals,
            value: '1234567890123456',
            scene: UidHideScene.reply,
            action: UidHideAction.hide,
          ),
        ],
      );
      final result = set.match(
        scene: UidHideScene.reply,
        uid: '1234567890123456',
      );
      expect(result, isNotNull);
      expect(result!.action, UidHideAction.hide);
    });

    test('disabled set returns null', () {
      final set = UidHideRuleSet(disabled: true);
      set.addTarget(value: '123', matchType: UidHideMatchType.equals);
      expect(set.match(scene: UidHideScene.reply, uid: '123'), isNull);
    });

    test('single rule disabled returns null', () {
      final set = UidHideRuleSet(
        rules: [
          UidHideRule(
            matchType: UidHideMatchType.equals,
            value: '123',
            scene: UidHideScene.reply,
            enabled: false,
          ),
        ],
      );
      expect(set.match(scene: UidHideScene.reply, uid: '123'), isNull);
    });

    test('length 16 matches 16-digit uid', () {
      final set = UidHideRuleSet();
      set.addTarget(
        value: '16',
        matchType: UidHideMatchType.length,
        action: UidHideAction.collapse,
      );
      final result = set.match(
        scene: UidHideScene.video,
        uid: '1234567890123456',
      );
      expect(result, isNotNull);
      expect(result!.action, UidHideAction.collapse);
    });

    test('wrong scene returns null', () {
      final set = UidHideRuleSet(
        rules: [
          UidHideRule(
            matchType: UidHideMatchType.equals,
            value: '123',
            scene: UidHideScene.reply,
          ),
        ],
      );
      expect(set.match(scene: UidHideScene.dynamic, uid: '123'), isNull);
    });
  });

  group('addTarget', () {
    test('creates rules for all 3 scenes', () {
      final set = UidHideRuleSet();
      set.addTarget(value: '123', matchType: UidHideMatchType.equals);
      expect(set.rules.length, 3);
      expect(set.rulesFor(UidHideScene.reply).length, 1);
      expect(set.rulesFor(UidHideScene.video).length, 1);
      expect(set.rulesFor(UidHideScene.dynamic).length, 1);
    });

    test('idempotent second call returns false', () {
      final set = UidHideRuleSet();
      set.addTarget(value: '123', matchType: UidHideMatchType.equals);
      final added = set.addTarget(
        value: '123',
        matchType: UidHideMatchType.equals,
      );
      expect(added, isFalse);
      expect(set.rules.length, 3);
    });

    test('does not overwrite existing action', () {
      final set = UidHideRuleSet();
      set.addTarget(
        value: '123',
        matchType: UidHideMatchType.equals,
        action: UidHideAction.mask,
      );
      set.addTarget(
        value: '123',
        matchType: UidHideMatchType.equals,
        action: UidHideAction.collapse,
      );
      final replyRules = set.rulesFor(UidHideScene.reply);
      expect(replyRules.first.action, UidHideAction.mask);
    });
  });

  group('removeRule and removeTarget', () {
    test('removeRule only removes one scene', () {
      final set = UidHideRuleSet();
      set.addTarget(value: '123', matchType: UidHideMatchType.equals);
      final rule = set.rulesFor(UidHideScene.reply).first;
      set.removeRule(rule);
      expect(set.rulesFor(UidHideScene.reply).isEmpty, isTrue);
      expect(set.rulesFor(UidHideScene.video).isNotEmpty, isTrue);
      expect(set.rulesFor(UidHideScene.dynamic).isNotEmpty, isTrue);
    });

    test('removeTarget removes all 3 scene rules', () {
      final set = UidHideRuleSet();
      set.addTarget(value: '123', matchType: UidHideMatchType.equals);
      set.removeTarget(set.rules.first);
      expect(set.rules.isEmpty, isTrue);
    });
  });

  group('encode and decode', () {
    test('roundtrip preserves data', () {
      final set = UidHideRuleSet();
      set.addTarget(
        value: '123',
        matchType: UidHideMatchType.equals,
        action: UidHideAction.mask,
      );
      set.addTarget(
        value: '16',
        matchType: UidHideMatchType.length,
        action: UidHideAction.collapse,
      );
      final encoded = set.encode();
      final decoded = UidHideRuleSet.decode(encoded);
      expect(decoded.rules.length, set.rules.length);
      expect(decoded.disabled, set.disabled);
    });

    test('decode invalid JSON returns empty set', () {
      final decoded = UidHideRuleSet.decode('not json at all');
      expect(decoded.rules.isEmpty, isTrue);
    });

    test('decode drops malformed rules', () {
      final decoded = UidHideRuleSet.decode('{"rules":[{"bad":true}]}');
      expect(decoded.rules.isEmpty, isTrue);
    });
  });

  group('equalsUids', () {
    test('returns only enabled equals rules', () {
      final set = UidHideRuleSet(
        rules: [
          UidHideRule(
            matchType: UidHideMatchType.equals,
            value: '123',
            scene: UidHideScene.reply,
          ),
          UidHideRule(
            matchType: UidHideMatchType.equals,
            value: '456',
            scene: UidHideScene.reply,
            enabled: false,
          ),
        ],
      );
      expect(set.equalsUids, contains(123));
      expect(set.equalsUids, isNot(contains(456)));
    });

    test('empty when disabled', () {
      final set = UidHideRuleSet(disabled: true);
      set.addTarget(value: '123', matchType: UidHideMatchType.equals);
      expect(set.equalsUids.isEmpty, isTrue);
    });

    test('excludes length rules', () {
      final set = UidHideRuleSet();
      set.addTarget(value: '16', matchType: UidHideMatchType.length);
      expect(set.equalsUids.isEmpty, isTrue);
    });

    test('filters non-numeric values', () {
      final set = UidHideRuleSet(
        rules: [
          UidHideRule(
            matchType: UidHideMatchType.equals,
            value: 'abc',
            scene: UidHideScene.reply,
          ),
        ],
      );
      expect(set.equalsUids.isEmpty, isTrue);
    });
  });

  group('toJson and tryFromJson', () {
    test('roundtrip preserves fields', () {
      final rule = UidHideRule(
        matchType: UidHideMatchType.equals,
        value: '123',
        scene: UidHideScene.reply,
        action: UidHideAction.mask,
        enabled: true,
      );
      final json = rule.toJson();
      final restored = UidHideRule.tryFromJson(json);
      expect(restored, isNotNull);
      expect(restored!.matchType, rule.matchType);
      expect(restored.value, rule.value);
      expect(restored.scene, rule.scene);
      expect(restored.action, rule.action);
      expect(restored.enabled, rule.enabled);
    });

    test('unknown action falls back to hide', () {
      final json = {
        'matchType': 'equals',
        'value': '123',
        'scene': 'reply',
        'action': 'unknown_action_xyz',
      };
      final rule = UidHideRule.tryFromJson(json);
      expect(rule, isNotNull);
      expect(rule!.action, UidHideAction.hide);
    });
  });
}
