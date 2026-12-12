import 'package:flutter/material.dart';

/// Material 3 shape scale（形状比例尺）。
///
/// M3 规范把形状收敛成固定档位，组件只能从中取档，不允许随手写圆角：
/// none 0 / extra-small 4 / small 8 / medium 12 / large 16 /
/// extra-large 28 / full（胶囊）。
///
/// 本文件是全仓库唯一允许出现「圆角数值」的地方——其他 UI 代码一律
/// 引用 [M3Shape]，方便整体调形制和验收（旧代码 500+ 处随手写的
/// `BorderRadius.circular(12/14/18/24…)` 会在分阶段重建中逐步收口到本表）。
abstract final class M3Shape {
  // 层级化圆角（同心）：卡片 24 / 列表 16 / 封面 8 / 微件 4。
  static const double none = 0;
  static const double extraSmall = 4;
  static const double small = 8;
  static const double medium = 12;
  static const double large = 16;
  static const double extraLarge = 24;

  /// 全圆（胶囊 / 头像）。
  static const double full = 999;

  static const Radius rExtraSmall = Radius.circular(extraSmall);
  static const Radius rSmall = Radius.circular(small);
  static const Radius rMedium = Radius.circular(medium);
  static const Radius rLarge = Radius.circular(large);
  static const Radius rExtraLarge = Radius.circular(extraLarge);

  /// 列表项 / 输入框 / 小卡片。
  static const BorderRadius cardSmall = BorderRadius.all(rMedium);

  /// 内容卡片 / 对话框按钮。
  static const BorderRadius card = BorderRadius.all(rLarge);

  /// 大卡片 / 底部弹层顶部（M3 bottom sheet 默认 28）。
  static const BorderRadius sheet = BorderRadius.vertical(top: rExtraLarge);

  /// 对话框（M3 对话框 28）。
  static const BorderRadius dialog = BorderRadius.all(rExtraLarge);

  /// 胶囊形（按钮、chip、搜索框、FAB）。
  static const StadiumBorder stadium = StadiumBorder();
}

/// Material 3 elevation / tonal surface 规则。
///
/// M3 的「海拔」不是阴影厚度，而是**表面色调层级**：
/// surface-dim / surface / surface-container-lowest…highest 共 6 级，
/// 海拔越高越亮（暗色主题反之），阴影只在需要「脱离内容面」的组件上使用。
///
/// 本文件规定每类组件用哪一级表面，UI 代码只引用这里有语义的名字。
abstract final class M3Surface {
  /// 页面底色（scaffold）。
  static Color page(ColorScheme s) => s.surface;

  /// 页面内一级容器（卡片、列表分组）。
  static Color container(ColorScheme s) => s.surfaceContainerLow;

  /// 悬浮元素（底部导航条、迷你播放器、对话框）。
  static Color raised(ColorScheme s) => s.surfaceContainer;

  /// 高海拔元素（下拉菜单、提示条、选中列表项）。
  static Color elevated(ColorScheme s) => s.surfaceContainerHigh;

  /// 反色面（snackbar、tooltip）。
  static Color inverse(ColorScheme s) => s.inverseSurface;

  /// 阴影只给真正悬浮的组件；其余一律 0。
  static const double elevationNone = 0;
  static const double elevationRaised = 1;
  static const double elevationFloating = 3;
  static const double elevationOverlay = 6;
}

/// Material 3 state layer（状态层）透明度规范值。
///
/// 所有交互反馈都用这组数字，不允许各处手写 alpha。
abstract final class M3State {
  static const double hover = .08;
  static const double focus = .10;
  static const double pressed = .10;
  static const double dragged = .16;
  static const double disabledContent = .38;
  static const double disabledContainer = .12;
}

/// Material 3 动效 token（时长 + 缓动 + 可中断性）。
///
/// 三种速度档（M3 motion-physics）：
/// - [emphasized]：大幅空间变化 / 页面转场；
/// - [standard]：常规状态切换（选中、展开、开合）；
/// - [short]：即时反馈（按压、ripple 跟随）。
abstract final class M3Motion {
  static const Duration short1 = Duration(milliseconds: 50);
  static const Duration short2 = Duration(milliseconds: 100);
  static const Duration short4 = Duration(milliseconds: 200);
  static const Duration medium1 = Duration(milliseconds: 250);
  static const Duration medium2 = Duration(milliseconds: 300);
  static const Duration medium4 = Duration(milliseconds: 400);
  static const Duration long1 = Duration(milliseconds: 450);
  static const Duration long2 = Duration(milliseconds: 500);

  static const Curve standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve standardDecelerate = Cubic(0.0, 0.0, 0.0, 1.0);
  static const Curve standardAccelerate = Cubic(0.3, 0.0, 1.0, 1.0);
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  /// 弹性回弹（M3 Expressive 的 spring 近似：单弹簧过冲后落定）。
  /// Flutter 内置 Curves.easeOutBack 与 M3 spring 的过冲量接近，
  /// 用于「选中态缩放」这类可中断的小幅变化。
  static const Curve spring = Curves.easeOutBack;
}
