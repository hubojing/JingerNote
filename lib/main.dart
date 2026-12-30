import 'package:flutter/material.dart';
import 'package:jingernote/theme/app_theme.dart';
import 'package:jingernote/pages/main_shell.dart';
import 'package:jingernote/util/hide_splash.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeManager.init();
  runApp(const JingerNoteApp());
  // 首帧渲染后隐藏 HTML 首屏加载占位（Web 端生效，移动端为空操作）。
  WidgetsBinding.instance.addPostFrameCallback((_) => hideSplash());
}

class JingerNoteApp extends StatelessWidget {
  const JingerNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeManager.mode,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'JingerNote',
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: themeMode,
          debugShowCheckedModeBanner: false,
          builder: (context, child) {
            final scheme = Theme.of(context).colorScheme;
            return Container(
              // 内容区跟随浏览器窗口宽度（响应式铺满），不再固定 960 居中。
              color: scheme.surface,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth,
                      minHeight: constraints.maxHeight,
                    ),
                    child: child,
                  );
                },
              ),
            );
          },
          home: const MainShell(),
        );
      },
    );
  }
}
