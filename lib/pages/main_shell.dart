import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:jingernote/pages/home_page.dart';
import 'package:jingernote/pages/categories_page.dart';
import 'package:jingernote/pages/settings_page.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/storage_backend.dart';
import 'package:jingernote/utils/data_io.dart';

/// 应用主框架：移动端底部导航栏 + 桌面端左侧导航栏。
/// 三个主区：日记 / 分类 / 我的。
/// 搜索在日记页右上角就地展开，同步中心入口在「我的」页顶部，均不占导航格。
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  final List<Widget> _pages = const [
    HomePage(),
    CategoriesPage(),
    SettingsPage(),
  ];

  @override
  void initState() {
    super.initState();
    _checkSafPermission();
  }

  /// 启动后检查已配置的 SAF 保存目录在冷启动后是否仍可读写（重启后持久授权可能失效）。
  /// 用「真实读取一次」来判定（比仅比对授权记录更可靠）；不可访问则提示用户重新选择，
  /// 避免「文件夹里有数据、App 却显示空白」。
  Future<void> _checkSafPermission() async {
    if (kIsWeb) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        // 先确保冷启动已完成一次数据加载（顺带把 _rootDirectory 解析好）。
        await DiaryService.getDiaries();
        // 本次会话刚通过选择器设定过目录（临时授权有效），不弹窗，避免误扰。
        if (DiaryService.safJustPicked) return;

        final root = DiaryService.cachedRootDirectory;
        if (root == null || !mounted) return;

        final loadErr = DiaryService.lastLoadError;
        // 读取成功（无异常）则无需提示，无论 SAF 还是绝对路径模式均视为正常。
        if (loadErr == null) return;

        final isSaf = isSafUri(root);
        final content = isSaf
            ? '之前选择的保存文件夹访问授权已失效，日记无法正常读取。'
                '请重新选择保存目录以恢复数据。'
            : '无法读取保存目录（可能是缺少「所有文件访问」权限，或目录不存在）。'
                '请重新选择保存目录，或在系统设置中授予「所有文件访问」权限后重试。';
        debugPrint('[JingerNote] 冷启动自检失败: root=$root, '
            'isSaf=$isSaf, lastLoadError=$loadErr');

        // 授权失效 / 无法访问：提示重新选择以恢复。
        final re = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('保存目录无法访问'),
            content: Text(content),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('稍后'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('重新选择'),
              ),
            ],
          ),
        );
        if (re == true && mounted) {
          await pickAndSetRootDirectory(context);
        }
      } catch (_) {
        // 检查失败不影响正常使用。
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isWide = MediaQuery.of(context).size.width >= 720;
    final content = IndexedStack(index: _index, children: _pages);

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              backgroundColor: scheme.surface,
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              labelType: NavigationRailLabelType.all,
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(LucideIcons.bookOpen),
                  label: Text('日记'),
                ),
                NavigationRailDestination(
                  icon: Icon(LucideIcons.folderOpen),
                  label: Text('分类'),
                ),
                NavigationRailDestination(
                  icon: Icon(LucideIcons.user),
                  label: Text('我的'),
                ),
              ],
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: scheme.outlineVariant.withOpacity(0.5),
            ),
            Expanded(child: content),
          ],
        ),
      );
    }

    return Scaffold(
      body: content,
      bottomNavigationBar: NavigationBar(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(LucideIcons.bookOpen), label: '日记'),
          NavigationDestination(
              icon: Icon(LucideIcons.folderOpen), label: '分类'),
          NavigationDestination(
              icon: Icon(LucideIcons.user), label: '我的'),
        ],
      ),
    );
  }
}
