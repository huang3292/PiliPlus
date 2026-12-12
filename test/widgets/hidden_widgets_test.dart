import 'package:PiliPlus/common/widgets/hidden_overlay.dart';
import 'package:PiliPlus/utils/filter/filter_engine.dart';
import 'package:PiliPlus/utils/filter/filter_rule.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 遮罩/折叠是纯展示层，之前只能装 APK 手点，这里用 widget test 把
/// 「初始挡住 → 点一下展开这一条」以及各种条目高度下的布局固定下来。
FilterDecision decision({
  FilterAction action = FilterAction.placeholder,
  FilterSource source = FilterSource.manual,
  String reason = '关键词命中',
  String? snippet = '带货',
}) => FilterDecision.hidden(
  action: action,
  source: source,
  reason: reason,
  snippet: snippet,
);

Widget wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

/// 模拟列表里的真实条目：高度由卡片决定。
Widget sized(double height, Widget child) =>
    SizedBox(width: 320, height: height, child: child);

const childText = '真实内容不应该被点到';

void main() {
  group('HiddenOverlay', () {
    testWidgets('初始只露出占位，原内容不可见也不可点穿', (tester) async {
      var childTapCount = 0;
      await tester.pumpWidget(
        wrap(
          sized(
            96,
            HiddenOverlay(
              label: '已隐藏 UP 主',
              decision: decision(),
              child: GestureDetector(
                onTap: () => childTapCount++,
                child: const Text(childText),
              ),
            ),
          ),
        ),
      );

      expect(find.text('已隐藏 UP 主'), findsOneWidget);
      expect(find.textContaining('命中「带货」'), findsOneWidget);
      expect(find.textContaining('点击展开'), findsOneWidget);

      // 原内容仍在树里（列表计数/分页不变），但被 Opacity(0) 藏起来。
      final opacity = tester.widget<Opacity>(
        find.ancestor(
          of: find.text(childText),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0);

      // 点在原内容的位置上，只有遮罩的 InkWell 收到，不会误触条目。
      await tester.tap(find.text(childText), warnIfMissed: false);
      await tester.pump();
      expect(childTapCount, 0, reason: '遮罩期间不能点穿到原条目');
      expect(find.text('已隐藏 UP 主'), findsNothing, reason: '这一条已展开');
    });

    testWidgets('点一下只展开这一条，保留原内容', (tester) async {
      await tester.pumpWidget(
        wrap(
          sized(
            96,
            HiddenOverlay(
              label: '已隐藏',
              decision: decision(),
              child: const Text(childText),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(InkWell));
      await tester.pump();

      expect(find.text(childText), findsOneWidget);
      expect(find.text('已隐藏'), findsNothing);
      expect(find.byType(Opacity), findsNothing, reason: '展开后不该再包透明层');
    });

    testWidgets('没有 snippet 时只显示规则原因', (tester) async {
      await tester.pumpWidget(
        wrap(
          sized(
            96,
            HiddenOverlay(
              label: '已隐藏',
              decision: decision(snippet: null, reason: 'UID 在黑名单'),
              child: const Text(childText),
            ),
          ),
        ),
      );

      expect(find.textContaining('UID 在黑名单'), findsOneWidget);
      expect(find.textContaining('命中「'), findsNothing);
    });

    testWidgets('snippet 和 reason 都空时退化成「点击展开」', (tester) async {
      await tester.pumpWidget(
        wrap(
          sized(
            96,
            HiddenOverlay(
              label: '已隐藏',
              decision: decision(snippet: null, reason: ''),
              child: const Text(childText),
            ),
          ),
        ),
      );

      expect(find.text('点击展开'), findsOneWidget);
    });

    // 被隐藏的楼中楼可能只有一行高，塞不下图标 + 两行说明。
    // 之前直接 RenderFlex overflow（真机上是黄黑条纹），这里按高度分档。
    testWidgets('矮条目（52 以下）退化成单行，不溢出', (tester) async {
      await tester.pumpWidget(
        wrap(
          sized(
            40,
            HiddenOverlay(
              label: '已隐藏的评论',
              decision: decision(),
              child: const Text(childText),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.textContaining('已隐藏的评论'), findsOneWidget);
      expect(find.textContaining('点击展开'), findsOneWidget);
    });

    testWidgets('极矮条目（30 以下）只留图标，不溢出', (tester) async {
      await tester.pumpWidget(
        wrap(
          sized(
            22,
            HiddenOverlay(
              label: '已隐藏的评论',
              decision: decision(),
              child: const Text(childText),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(Icon), findsOneWidget);
      expect(find.text('已隐藏的评论'), findsNothing);
    });

    testWidgets('矮条目的占位依旧可点击展开', (tester) async {
      await tester.pumpWidget(
        wrap(
          sized(
            22,
            HiddenOverlay(
              label: '已隐藏的评论',
              decision: decision(),
              child: const Text(childText),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(InkWell));
      await tester.pump();
      expect(find.text(childText), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
    });
  });

  group('HiddenCollapse', () {
    testWidgets('单列列表（高度不受限）用窄条布局', (tester) async {
      await tester.pumpWidget(
        wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HiddenCollapse(
                label: '已折叠',
                decision: decision(action: FilterAction.collapse),
                child: const Text(childText),
              ),
            ],
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('点击展开'), findsNothing);
      // 来源会拼进标题：手动规则
      expect(find.textContaining('手动规则'), findsOneWidget);
      expect(find.textContaining('命中「带货」'), findsOneWidget);
      expect(find.text(childText), findsNothing);
    });

    testWidgets('双列网格格子有固定高度时用居中大块布局', (tester) async {
      await tester.pumpWidget(
        wrap(
          sized(
            180,
            HiddenCollapse(
              label: '已折叠',
              decision: decision(action: FilterAction.collapse),
              child: const Text(childText),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('点击展开'), findsOneWidget);
      expect(find.text('展开'), findsNothing);
      expect(find.textContaining('已折叠'), findsOneWidget);
    });

    testWidgets('点一下展开，恢复原卡片', (tester) async {
      await tester.pumpWidget(
        wrap(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HiddenCollapse(
                label: '已折叠',
                decision: decision(action: FilterAction.collapse),
                child: const Text(childText),
              ),
            ],
          ),
        ),
      );

      expect(find.text(childText), findsNothing);
      await tester.tap(find.byType(InkWell));
      await tester.pump();

      expect(find.text(childText), findsOneWidget);
      expect(find.text('展开'), findsNothing);
    });

    testWidgets('边界高度 120 走大块布局，119 走窄条', (tester) async {
      Future<void> pumpAt(double height) => tester.pumpWidget(
        wrap(
          sized(
            height,
            HiddenCollapse(
              label: '已折叠',
              decision: decision(action: FilterAction.collapse),
              child: const Text(childText),
            ),
          ),
        ),
      );

      await pumpAt(120);
      expect(find.text('点击展开'), findsOneWidget);

      await pumpAt(119);
      expect(find.text('展开'), findsOneWidget);
    });
  });
}
