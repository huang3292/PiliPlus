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
}
