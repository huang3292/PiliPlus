import 'package:PiliPlus/utils/uid_hide/uid_hide_rule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeUid', () {
    test('正常数字串 trim 后保留', () {
      expect(normalizeUid(' 5430941 '), '5430941');
      expect(normalizeUid('3706948297951613'), '3706948297951613');
    });
    test('空/超长/非数字返回 null', () {
      expect(normalizeUid(null), isNull);
      expect(normalizeUid(''), isNull);
      expect(normalizeUid('   '), isNull);
      expect(normalizeUid('123456789012345678901'), isNull);
      expect(normalizeUid('12a45'), isNull);
      expect(normalizeUid('-123'), isNull);
      expect(normalizeUid('１２３'), isNull);
    });
  });

  group('normalizeLength', () {
    test('1~20 合法', () {
      expect(normalizeLength(1), 1);
      expect(normalizeLength(16), 16);
      expect(normalizeLength(20), 20);
    });
    test('越界与 null 返回 null', () {
      expect(normalizeLength(null), isNull);
      expect(normalizeLength(0), isNull);
      expect(normalizeLength(21), isNull);
      expect(normalizeLength(-3), isNull);
    });
  });

  group('UidHideRule.matches', () {
    test('equals 精确匹配', () {
      final rule = UidHideRule.forUid('5430941', UidHideAction.hide);
      expect(rule.matches('5430941'), isTrue);
      expect(rule.matches('5430942'), isFalse);
      expect(rule.matches(null), isFalse);
      expect(rule.matches(''), isFalse);
    });
    test('length 按十进制位数匹配', () {
      final rule = UidHideRule.forLength(16, UidHideAction.mask);
      expect(rule.matches('3706948297951613'), isTrue);
      expect(rule.matches('5430941'), isFalse);
    });
  });

  group('toJson/fromJson', () {
    test('往返一致', () {
      for (final rule in [
        UidHideRule.forUid('123', UidHideAction.collapse),
        UidHideRule.forLength(9, UidHideAction.defaultAction),
      ]) {
        expect(
          UidHideRule.fromJson(rule.toJson())?.toJson(),
          rule.toJson(),
        );
      }
    });
    test('脏数据返回 null', () {
      expect(UidHideRule.fromJson(null), isNull);
      expect(UidHideRule.fromJson('x'), isNull);
      expect(UidHideRule.fromJson({'matchType': 'unknown'}), isNull);
      expect(
        UidHideRule.fromJson({
          'matchType': 'equals',
          'uid': 'abc',
          'action': 'hide',
        }),
        isNull,
      );
      expect(
        UidHideRule.fromJson({
          'matchType': 'length',
          'length': 99,
          'action': 'hide',
        }),
        isNull,
      );
      expect(
        UidHideRule.fromJson({
          'matchType': 1,
          'uid': '123',
          'action': 'hide',
        }),
        isNull,
      );
      expect(
        UidHideRule.fromJson({
          'matchType': 'length',
          'length': '9',
          'action': 'hide',
        }),
        isNull,
      );
      expect(
        UidHideRule.fromJson({
          'matchType': 'equals',
          'uid': '123',
          'action': 'nope',
        }),
        isNull,
      );
    });
  });

  group('枚举解析', () {
    test('fromName 正确/未知返回 null', () {
      expect(UidHideScene.fromName('dynamic'), UidHideScene.dynamic);
      expect(UidHideScene.fromName('nope'), isNull);
      expect(
        UidHideAction.fromName('defaultAction'),
        UidHideAction.defaultAction,
      );
      expect(UidHideAction.fromName(null), isNull);
      expect(UidHideMatchType.fromName('length'), UidHideMatchType.length);
    });
    test('隐藏方式集合四档、默认隐藏方式仅三档', () {
      expect(UidHideAction.values.length, 4);
      expect(UidHideAction.realActions, [
        UidHideAction.hide,
        UidHideAction.mask,
        UidHideAction.collapse,
      ]);
    });
  });
}
