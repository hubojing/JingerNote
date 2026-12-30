import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// JingerNote 全局主题与主题模式管理。
///
/// 设计基线：纯正 Material You —— 单一品牌种子色派生明暗两套 ColorScheme，
/// 字阶直接使用 Typography.material2021（M3 官方字阶），圆角统一为 M3 shape scale
/// （4 / 8 / 12 / 16 / 28）；列表采用纯白通栏行 + 1px 分隔线，不用圆角卡片。
class AppTheme {
  /// 唯一品牌种子色。明暗主题共用同一种子，暗色由 fromSeed 自行派生，
  /// 不再为深色单独配一个种子（那会破坏 tonal 色阶的一致性）。
  static const Color seed = Color(0xFF4F46E5);

  /// Flutter 3.19 的 ColorScheme 尚无 surfaceContainer*，
  /// 用 surface ↔ surfaceVariant 插值近似 M3 的五级 tonal 表面色阶。
  /// 浅色插值保持克制（≈ tone 99/98/97）：整屏以纯白为主、几乎看不出紫调，
  /// 只留极轻的层级差，避免「淡紫色矩形」；深色仍走 tone 10/12/17。
  static const double _lightStep = 0.08;
  static const double _darkStep = 0.24;

  /// 逼近 M3 surfaceContainerLow（第一级）。
  static Color surfaceLow(ColorScheme scheme) => _container(scheme, 1);

  /// 逼近 M3 surfaceContainer（第二级）。
  static Color surfaceContainer(ColorScheme scheme) => _container(scheme, 2);

  /// 逼近 M3 surfaceContainerHigh（第三级）。
  static Color surfaceHigh(ColorScheme scheme) => _container(scheme, 3);

  /// 页面底色：浅色直接用近纯白的 surface，保证整屏以纯白为主；
  /// 深色同样用 surface。
  static Color pageSurface(ColorScheme scheme) => scheme.surface;

  /// 卡片表面：与页面同色（浅色纯白、深色 surface），不再用色块制造层次。
  /// 层次改由 1px 中性分隔线 + 字阶 + 按压态建立（通栏列表）。
  static Color cardSurface(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark ? surfaceLow(scheme) : scheme.surface;

  static Color _container(ColorScheme scheme, int level) {
    final step = scheme.brightness == Brightness.dark ? _darkStep : _lightStep;
    return Color.lerp(scheme.surface, scheme.surfaceVariant, step * level)!;
  }

  static ThemeData _base(Brightness brightness) {
    // 唯一来源：fromSeed。不 copyWith(surface/onSurface) 覆盖 tonal 色阶。
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      // 各平台最常见、最清晰的无衬线中文字体栈；字阶本身走 M3 默认。
      fontFamily: 'Microsoft YaHei',
      fontFamilyFallback: const [
        'PingFang SC',
        'Hiragino Sans GB',
        'Source Han Sans SC',
        'Noto Sans CJK SC',
        'Noto Sans SC',
        'WenQuanYi Micro Hei',
        'sans-serif',
      ],
      scaffoldBackgroundColor: pageSurface(scheme),

      // ── AppBar：标题用 M3 titleLarge（w400），不覆盖成 w700 ──
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),

      // ── Card：通栏列表容器，纯白无圆角、无描边、无阴影 ──
      cardTheme: CardTheme(
        color: cardSurface(scheme),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
      ),

      // ── 输入框：M3 filled text field，顶部 4dp 圆角 + 底部指示线 ──
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardSurface(scheme),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),

      // 按钮 / FAB / TabBar / NavigationBar 一律走框架 M3 默认：
      // 胶囊按钮、primaryContainer 的 tonal FAB、药丸导航指示器。

      // ── Chip：无灰框、克制圆角（分类筛选已改用无框文字 Tab）──
      chipTheme: ChipThemeData(
        backgroundColor: cardSurface(scheme),
        selectedColor: scheme.secondaryContainer,
        disabledColor: scheme.onSurface.withOpacity(0.12),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        secondaryLabelStyle: TextStyle(color: scheme.onSecondaryContainer),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide.none,
        ),
        brightness: brightness,
      ),

      // ── 通栏列表分隔线：浅色用中性极淡灰，不带紫调 ──
      dividerTheme: DividerThemeData(
        color: brightness == Brightness.dark
            ? scheme.outlineVariant.withOpacity(0.5)
            : const Color(0xFFE8E8EB),
        thickness: 1,
        space: 1,
      ),
      popupMenuTheme: PopupMenuThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        color: surfaceHigh(scheme),
        textStyle: TextStyle(color: scheme.onSurface),
      ),

      // ── 对话框 28dp、底部弹层 28dp（M3 shape scale）──
      dialogTheme: DialogTheme(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        backgroundColor: surfaceHigh(scheme),
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        backgroundColor: surfaceContainer(scheme),
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        actionTextColor: scheme.primary,
      ),

      // 列表保持紧凑（用户审美基线），文字样式交给 M3 默认。
      listTileTheme: ListTileThemeData(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        iconColor: scheme.onSurfaceVariant,
      ),

      // 不设置 textTheme：ThemeData 在 useMaterial3 下自动采用
      // Typography.material2021 + fontFamily/字体回退栈。
    );
  }

  static final ThemeData light = _base(Brightness.light);
  static final ThemeData dark = _base(Brightness.dark);
}

/// 主题模式持久化管理：跟随系统 / 浅色 / 深色
class ThemeManager {
  static const String _key = 'jingernote_theme_mode';
  static final ValueNotifier<ThemeMode> mode =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(_key);
      if (value != null) {
        mode.value = ThemeMode.values.firstWhere(
          (m) => m.name == value,
          orElse: () => ThemeMode.system,
        );
      }
    } catch (_) {
      // 读取失败时退回系统默认
    }
  }

  static Future<void> set(ThemeMode m) async {
    mode.value = m;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, m.name);
    } catch (_) {
      // 写入失败不影响当前会话
    }
  }
}
