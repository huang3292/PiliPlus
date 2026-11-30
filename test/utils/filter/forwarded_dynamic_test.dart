import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:flutter_test/flutter_test.dart';

FilterRule _rule(
  int uid, {
  required int id,
  required FilterAction action,
  FilterSource source = FilterSource.manual,
}) => FilterRule(
  id: id,
  targets: const {FilterTarget.dyn},
  conditions: [
    FilterCondition(
      field: FilterField.uid,
      op: FilterOp.equals,
      values: [uid.toString()],
    ),
  ],
  action: action,
  source: source,
);

FilterEngine _engine(
  List<FilterRule> rules, {
  List<FilterExempt> exempts = const [],
  List<FilterExempt> officialBlacklist = const [],
  Map<FilterTarget, FilterAction> display = const {},
}) => FilterEngine(
  FilterConfig(
    rules: rules,
    exempts: exempts,
    officialBlacklist: officialBlacklist,
    display: display,
  ),
);

void main() {
  const forwarder = FilterSubject(uid: 1);
  const originalAuthor = FilterSubject(uid: 2);

  test('either author local hit precedes official and manual hits', () {
    final decision = _engine(
      [
        _rule(
          1,
          id: 1,
          action: FilterAction.remove,
        ),
        _rule(
          2,
          id: 2,
          action: FilterAction.placeholder,
          source: FilterSource.local,
        ),
      ],
      officialBlacklist: const [FilterExempt(id: 1, uid: 1)],
      display: const {FilterTarget.dyn: FilterAction.remove},
    ).decideAny(
      target: FilterTarget.dyn,
      subjects: const [forwarder, originalAuthor],
    );

    expect(decision.source, FilterSource.local);
    expect(decision.action, FilterAction.placeholder);
  });

  test('official hit on one author precedes manual and legacy hits', () {
    final decision = _engine(
      [
        _rule(
          1,
          id: 1,
          action: FilterAction.remove,
        ),
        _rule(
          2,
          id: 2,
          action: FilterAction.remove,
          source: FilterSource.legacy,
        ),
      ],
      officialBlacklist: const [FilterExempt(id: 1, uid: 1)],
      display: const {FilterTarget.dyn: FilterAction.collapse},
    ).decideAny(
      target: FilterTarget.dyn,
      subjects: const [forwarder, originalAuthor],
    );

    expect(decision.source, FilterSource.official);
    expect(decision.action, FilterAction.collapse);
  });

  test('same priority conflicts use the strictest action across authors', () {
    final placeholderAndCollapse = _engine([
      _rule(1, id: 1, action: FilterAction.placeholder),
      _rule(2, id: 2, action: FilterAction.collapse),
    ]).decideAny(
      target: FilterTarget.dyn,
      subjects: const [forwarder, originalAuthor],
    );
    expect(placeholderAndCollapse.action, FilterAction.collapse);

    final collapseAndRemove = _engine([
      _rule(1, id: 1, action: FilterAction.collapse),
      _rule(2, id: 2, action: FilterAction.remove),
    ]).decideAny(
      target: FilterTarget.dyn,
      subjects: const [originalAuthor, forwarder],
    );
    expect(collapseAndRemove.action, FilterAction.remove);
  });

  test('whitelist only exempts its own author', () {
    final decision = _engine(
      [
        _rule(
          1,
          id: 1,
          action: FilterAction.remove,
          source: FilterSource.local,
        ),
        _rule(2, id: 2, action: FilterAction.collapse),
      ],
      exempts: const [FilterExempt(id: 1, uid: 1)],
    ).decideAny(
      target: FilterTarget.dyn,
      subjects: const [forwarder, originalAuthor],
    );

    expect(decision.source, FilterSource.manual);
    expect(decision.action, FilterAction.collapse);
  });
}
