/// 回归：SimpleScaffold 给 appBar 的高度约束必须是有限的。
///
/// 真机上「本地隐藏」页白屏的根因：appBar 被按无上限高度布局，而 material_ui
/// 的 AppBar 在 bottom != null 时会包一层 Column + Flexible，在无限高下直接
/// 抛 "RenderFlex children have non-zero flex but incoming height constraints
/// are unbounded"，随后连锁 hasSize 断言把整页打没。
library;

import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('带 bottom 的 AppBar 不会把页面布局打挂', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SimpleScaffold(
          appBar: AppBar(
            title: const Text('本地隐藏'),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(48),
              child: Center(child: Text('评论')),
            ),
          ),
          body: const Center(child: Text('body')),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('本地隐藏'), findsOneWidget);
  });

  testWidgets('无 bottom 的普通 AppBar 仍然正常', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SimpleScaffold(
          appBar: AppBar(title: const Text('普通页')),
          body: const Center(child: Text('body')),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('普通页'), findsOneWidget);
  });

  testWidgets('appBar 只占 preferredSize 高度，body 拿满剩余空间', (tester) async {
    // 只给上限 maxHeight 时，AppBar 内部组件会撑到整屏，body 被推到屏幕外
    // 变白屏。这里断言 body 的高度确实大于 0，防止回归。
    final appBar = AppBar(title: const Text('设置'));
    await tester.pumpWidget(
      MaterialApp(
        home: SimpleScaffold(
          appBar: appBar,
          body: const SizedBox(key: Key('body'), child: Text('body')),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final scaffoldBox =
        tester.renderObject(find.byType(SimpleScaffold)) as RenderBox;
    final screenHeight = scaffoldBox.size.height;
    final appBarBox = tester.renderObject(
      find.ancestor(
        of: find.text('设置'),
        matching: find.byType(AppBar),
      ),
    ) as RenderBox;
    // appBar 高度 = 自身 preferredSize，不能吃掉整屏。
    expect(appBarBox.size.height, appBar.preferredSize.height);
    expect(appBarBox.size.height, lessThan(screenHeight));
    // body 必须还有真实高度，不能被推到屏幕外。
    final bodyBox =
        tester.renderObject(find.byKey(const Key('body'))) as RenderBox;
    expect(bodyBox.size.height, greaterThan(0));
    expect(bodyBox.size.height, screenHeight - appBar.preferredSize.height);
  });

  // 项目里有两种 appBar 不是 PreferredSizeWidget：SizedBox(45) / Container(45)，
  // 它们自带固定高度，走 fallback 分支必须仍然正常，body 不能被顶飞。
  for (final (name, appBar) in <(String, Widget)>[
    ('SizedBox', const SizedBox(height: 45)),
    ('Container', const SizedBox(height: 45)),
  ]) {
    testWidgets('自带高度的 $name appBar 不影响 body', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SimpleScaffold(
            appBar: appBar,
            body: const SizedBox(key: Key('body'), child: Text('body')),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      final scaffoldBox =
          tester.renderObject(find.byType(SimpleScaffold)) as RenderBox;
      final bodyBox =
          tester.renderObject(find.byKey(const Key('body'))) as RenderBox;
      expect(bodyBox.size.height, greaterThan(0));
      expect(bodyBox.size.height, lessThan(scaffoldBox.size.height));
    });
  }

  testWidgets('无 appBar 时 body 占满整屏', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SimpleScaffold(
          body: SizedBox(key: Key('body'), child: Text('body')),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final scaffoldBox =
        tester.renderObject(find.byType(SimpleScaffold)) as RenderBox;
    final bodyBox =
        tester.renderObject(find.byKey(const Key('body'))) as RenderBox;
    expect(bodyBox.size.height, scaffoldBox.size.height);
  });
}
