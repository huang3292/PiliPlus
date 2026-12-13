import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/slotted_layout_helper.dart';
import 'package:flutter/rendering.dart' show ChildLayoutHelper;
import 'package:material_ui/material_ui.dart';

class SimpleScaffold extends StatelessWidget {
  const SimpleScaffold({
    super.key,
    this.backgroundColor,
    this.fab,
    this.appBar,
    required this.body,
  });

  final Color? backgroundColor;
  final Widget? fab;
  final Widget? appBar;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final appBar = this.appBar;
    return Material(
      color: backgroundColor,
      child: ScaffoldLayout(
        fab: fab,
        appBar: appBar,
        // 用 AppBar 声明的高度做紧约束，避免它吃掉整屏把 body 推到屏幕外。
        appBarHeight: appBar is PreferredSizeWidget
            ? appBar.preferredSize.height
            : null,
        body: body,
      ),
    );
  }
}

enum ScaffoldType { fab, appBar, body }

class ScaffoldLayout
    extends SlottedMultiChildRenderObjectWidget<ScaffoldType, RenderBox> {
  const ScaffoldLayout({
    super.key,
    this.fab,
    this.appBar,
    this.appBarHeight,
    required this.body,
  });

  final Widget? fab;
  final Widget? appBar;

  /// AppBar 自己声明的高度。有值时按紧约束布局 appBar，防止它撑满整屏。
  final double? appBarHeight;
  final Widget body;

  @override
  Iterable<ScaffoldType> get slots => ScaffoldType.values;

  @override
  Widget? childForSlot(slot) => switch (slot) {
    .fab => fab,
    .appBar => appBar,
    .body => body,
  };

  @override
  SlottedContainerRenderObjectMixin<ScaffoldType, RenderBox> createRenderObject(
    BuildContext context,
  ) {
    return _RenderScaffoldLayout(appBarHeight: appBarHeight);
  }
}

class _RenderScaffoldLayout extends RenderBox
    with
        SlottedContainerRenderObjectMixin<ScaffoldType, RenderBox>,
        SlottedLayoutMixin {
  _RenderScaffoldLayout({this.appBarHeight});

  /// 由 SimpleScaffold 从 AppBar.preferredSize 传入。
  final double? appBarHeight;

  RenderBox? get fab => childForSlot(.fab);
  RenderBox? get appBar => childForSlot(.appBar);
  RenderBox get body => childForSlot(.body)!;

  @override
  Iterable<ScaffoldType> get slots => ScaffoldType.values;

  @override
  void performLayout() {
    final constraints = this.constraints;
    size = constraints.biggest;

    final Offset bodyOffset;
    final BoxConstraints bodyConstraints;

    final appBar = this.appBar;
    if (appBar != null) {
      // appBar 必须用「紧高度」约束：
      // - 给 infinity 时，material_ui 的 AppBar 在 bottom != null 下的
      //   Column + Flexible 会抛 unbounded height，整页黑屏（本地隐藏页踩过）
      // - 只给上限 maxHeight 也不行：AppBar 内部有撑满可用高度的组件，会吃到
      //   整屏，body 的偏移 = 全屏高，被推到屏幕外变白屏（设置页踩过）
      // 所以用 AppBar 自己声明的 preferredSize.height 做紧约束，body 拿剩余空间。
      final height =
          appBarHeight ??
          ChildLayoutHelper.layoutChild(
            appBar,
            BoxConstraints.tightFor(width: constraints.maxWidth),
          ).height;
      // 有明确高度时再按紧约束摆一次，确保 AppBar 不会撑满整屏。
      if (appBarHeight != null) {
        ChildLayoutHelper.layoutChild(
          appBar,
          BoxConstraints.tightFor(
            width: constraints.maxWidth,
            height: height,
          ),
        );
      }
      setOffset(appBar, .zero);

      bodyOffset = Offset(0, height);
      bodyConstraints = BoxConstraints.tightFor(
        width: constraints.maxWidth,
        height: math.max(constraints.maxHeight - height, 0.0),
      );
    } else {
      bodyOffset = .zero;
      bodyConstraints = constraints;
    }

    final body = this.body..layout(bodyConstraints);
    setOffset(body, bodyOffset);

    final fab = this.fab;
    if (fab != null) {
      final fabSize = ChildLayoutHelper.layoutChild(fab, constraints.loosen());
      setOffset(
        fab,
        Offset(
          constraints.maxWidth - fabSize.width,
          constraints.maxHeight - fabSize.height,
        ),
      );
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    void doPaint(RenderBox? child) {
      if (child != null) {
        context.paintChild(child, getOffset(child) + offset);
      }
    }

    doPaint(appBar);
    doPaint(body);
    doPaint(fab);
  }
}
