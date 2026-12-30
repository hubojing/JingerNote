import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/theme/app_theme.dart';

void main() {
  test('light 主题非空且为浅色', () {
    expect(AppTheme.light, isNotNull);
    expect(AppTheme.light.brightness, Brightness.light);
  });

  test('dark 主题非空且为深色', () {
    expect(AppTheme.dark, isNotNull);
    expect(AppTheme.dark.brightness, Brightness.dark);
  });

  test('明暗主题都是 Material 3', () {
    expect(AppTheme.light.useMaterial3, isTrue);
    expect(AppTheme.dark.useMaterial3, isTrue);
  });

  test('明暗共用同一个种子色，色阶完全由 fromSeed 派生', () {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
        seedColor: AppTheme.seed,
        brightness: brightness,
      );
      final theme = brightness == Brightness.light
          ? AppTheme.light
          : AppTheme.dark;
      expect(theme.colorScheme.primary, scheme.primary,
          reason: '$brightness 的 primary 必须来自唯一 seed');
      expect(theme.colorScheme.primaryContainer, scheme.primaryContainer);
      expect(theme.colorScheme.secondaryContainer, scheme.secondaryContainer);
      // 回归：旧实现用 copyWith 写死中性灰 surface，破坏 tonal 色阶。
      expect(theme.colorScheme.surface, scheme.surface,
          reason: '$brightness 的 surface 不能被硬编码覆盖');
      expect(theme.colorScheme.onSurface, scheme.onSurface);
      expect(theme.scaffoldBackgroundColor, AppTheme.pageSurface(scheme));
    }
  });

  test('表面色阶按 surface → surfaceVariant 插值，五级互不相等', () {
    for (final scheme in [
      AppTheme.light.colorScheme,
      AppTheme.dark.colorScheme,
    ]) {
      final low = AppTheme.surfaceLow(scheme);
      final container = AppTheme.surfaceContainer(scheme);
      final high = AppTheme.surfaceHigh(scheme);
      expect(low, isNot(scheme.surface));
      expect(low, isNot(scheme.surfaceVariant));
      expect(container, isNot(low));
      expect(high, isNot(container));
      expect(high, isNot(scheme.surfaceVariant));
      // 色阶应逐级向 surfaceVariant 靠拢（浅色递减、深色递增）。
      int distanceToVariant(Color c) => (c.red - scheme.surfaceVariant.red).abs() +
          (c.green - scheme.surfaceVariant.green).abs() +
          (c.blue - scheme.surfaceVariant.blue).abs();
      expect(distanceToVariant(low) > distanceToVariant(container), isTrue);
      expect(distanceToVariant(container) > distanceToVariant(high), isTrue);
    }
  });

  test('字阶采用 M3 官方字阶：标题回归常规字重', () {
    // Typography.material2021 的 titleLarge = 22px / w400。
    // 几何字阶由 locale 在 Theme.of 时合并，这里直接检查主题携带的 M3 几何表；
    // 同时守卫不再用自定义 textTheme 把标题覆盖成 w700。
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final typography = theme.typography;
      for (final geometry in [
        typography.englishLike,
        typography.dense,
        typography.tall,
      ]) {
        expect(geometry.titleLarge?.fontSize, 22);
        expect(geometry.titleLarge?.fontWeight, FontWeight.w400);
        expect(geometry.headlineSmall?.fontWeight, FontWeight.w400);
      }
      expect(theme.textTheme.titleLarge?.fontWeight, isNot(FontWeight.w700));
    }
  });

  test('圆角统一到 M3 shape scale：4 / 28，列表无圆角', () {
    final light = AppTheme.light;
    BorderRadius radiusOf(ShapeBorder shape) =>
        (shape as RoundedRectangleBorder).borderRadius as BorderRadius;

    final card = radiusOf(light.cardTheme.shape!);
    final chip = radiusOf(light.chipTheme.shape!);
    final dialog = radiusOf(light.dialogTheme.shape!);
    final sheet = radiusOf(light.bottomSheetTheme.shape!);
    final input = light.inputDecorationTheme.border! as OutlineInputBorder;

    expect(card.topLeft.x, 0, reason: '通栏列表容器不应有圆角');
    expect(chip.topLeft.x, 4);
    expect(dialog.topLeft.x, 28);
    expect(sheet.topLeft.x, 28);
    expect(input.borderRadius.topLeft.x, 4);
  });

  test('通栏列表：卡片与页面同色、无圆角无描边，层次由分隔线提供', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final scheme = theme.colorScheme;
      final page = theme.scaffoldBackgroundColor;
      final card = theme.cardTheme.color!;
      expect(page, AppTheme.pageSurface(scheme));
      expect(card, AppTheme.cardSurface(scheme));
      if (scheme.brightness == Brightness.light) {
        expect(card, page, reason: '浅色通栏列表与页面同纯白，不用色块制造层次');
      } else {
        expect(card, AppTheme.surfaceLow(scheme),
            reason: '深色卡片只比页面亮一级，保持克制层次');
      }
      final shape = theme.cardTheme.shape! as RoundedRectangleBorder;
      expect(shape.side.style, BorderStyle.none);
      expect(shape.borderRadius, BorderRadius.zero);
      expect(theme.cardTheme.elevation, 0);
    }
  });

  test('浅色纯白且分隔线中性，不出现淡紫底色、紫色矩形或紫色线', () {
    final scheme = AppTheme.light.colorScheme;
    final page = AppTheme.pageSurface(scheme);
    final card = AppTheme.cardSurface(scheme);
    expect(page, scheme.surface, reason: '浅色页面应以纯白为主');
    expect(card, scheme.surface, reason: '浅色列表行应与页面同纯白');
    final line = AppTheme.light.dividerTheme.color!;
    // 回归：曾经向 surfaceVariant 插值出 #F1EEF5 / #F8F4FA（明显偏紫）。
    expect((line.blue - line.green).abs(), lessThanOrEqualTo(3),
        reason: '分隔线必须中性，不能带紫调');
    expect((line.red - line.green).abs(), lessThanOrEqualTo(3));
    final chipShape = AppTheme.light.chipTheme.shape! as RoundedRectangleBorder;
    expect(chipShape.side.style, BorderStyle.none,
        reason: 'chip 不应有生硬的描边灰框');
  });

  test('FAB 不覆盖主题色，使用 M3 默认 tonal FAB', () {
    // Flutter 3.19 的 M3 FAB 默认 primaryContainer / onPrimaryContainer / 16dp。
    // 主题一旦写死 primary 背景就退化成 M2 观感，这里守卫它保持 null。
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      expect(theme.floatingActionButtonTheme.backgroundColor, isNull);
      expect(theme.floatingActionButtonTheme.foregroundColor, isNull);
      expect(theme.floatingActionButtonTheme.shape, isNull);
    }
  });
}
