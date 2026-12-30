import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:jingernote/pages/sync_center_page.dart';
import 'package:jingernote/theme/app_theme.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/utils/data_io.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.urlLauncher});

  /// 仅供测试注入；生产环境使用 url_launcher 打开外部链接。
  final Future<bool> Function(Uri uri)? urlLauncher;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? _dataDir;
  bool _loadingDir = true;

  @override
  void initState() {
    super.initState();
    _loadDataDir();
  }

  Future<void> _loadDataDir() async {
    if (kIsWeb) {
      setState(() => _loadingDir = false);
      return;
    }
    try {
      final dir = await DiaryService.getRootDirectory();
      if (mounted) {
        setState(() {
          _dataDir = dir;
          _loadingDir = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadingDir = false);
    }
  }

  Future<void> _openGitHub() async {
    const url = 'https://github.com/hubojing';
    final uri = Uri.parse(url);
    final launcher = widget.urlLauncher;
    try {
      final ok = launcher != null
          ? await launcher(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开 GitHub 链接')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开 GitHub 链接')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
          // 同步中心：低频工具，入口收敛到「我的」顶部，通栏列表行。
          Card(
            child: ListTile(
              leading: Icon(LucideIcons.refreshCw, color: scheme.primary),
              title: const Text('同步中心'),
              subtitle: Text('与电脑同步日记、扫码连接',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
              trailing: Icon(LucideIcons.chevronRight,
                  color: scheme.onSurfaceVariant),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const SyncCenterPage()),
              ),
            ),
          ),
          const Divider(height: 1),
          const _SectionTitle('外观'),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('主题模式',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('跟随系统、浅色或深色',
                      style: TextStyle(
                          fontSize: 13, color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 14),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeManager.mode,
                    builder: (ctx, mode, _) => SegmentedButton<ThemeMode>(
                      selected: {mode},
                      onSelectionChanged: (set) => ThemeManager.set(set.first),
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(LucideIcons.monitor),
                          label: Text('系统'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(LucideIcons.sun),
                          label: Text('浅色'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(LucideIcons.moon),
                          label: Text('深色'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          const _SectionTitle('数据'),
          Card(
            child: Column(
              children: [
                if (!kIsWeb)
                  ListTile(
                    leading: const Icon(LucideIcons.folderOpen),
                    title: const Text('数据保存目录'),
                    subtitle: Text(_loadingDir ? '读取中…' : (_dataDir ?? '未知')),
                    trailing: TextButton(
                      onPressed: () async {
                        await pickAndSetRootDirectory(context);
                        // 选完立即刷新显示，让用户看到真正生效的目录
                        if (mounted) _loadDataDir();
                      },
                      child: const Text('更改'),
                    ),
                  ),
                if (!kIsWeb)
                  const Divider(height: 1),
                if (!kIsWeb)
                  ListTile(
                    leading: const Icon(LucideIcons.upload),
                    title: const Text('导入日记'),
                    subtitle: const Text('从文件夹导入'),
                    onTap: () => pickAndImportDiary(context),
                  ),
                if (kIsWeb) ...[
                  ListTile(
                    leading: const Icon(LucideIcons.fileText),
                    title: const Text('导入单个日记 (.md)'),
                    onTap: () => pickAndImportDiary(context),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(LucideIcons.folderOpen),
                    title: const Text('导入所有日记 (.json)'),
                    onTap: () => pickAndImportAll(context),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(LucideIcons.download),
                    title: const Text('导出所有日记'),
                    onTap: () => exportAllDiariesAction(context),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          const _SectionTitle('关于'),
          Card(
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(LucideIcons.info),
                  title: Text('关于 JingerNote'),
                  subtitle: Text('版本 1.0.0 · 支持 Markdown 的跨平台笔记'),
                ),
                const Divider(height: 1, indent: 56),
                const ListTile(
                  leading: Icon(LucideIcons.user),
                  title: Text('作者'),
                  trailing: Text('jinger'),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(LucideIcons.github),
                  title: const Text('GitHub'),
                  subtitle: const Text('github.com/hubojing'),
                  trailing: const Icon(LucideIcons.externalLink, size: 18),
                  onTap: _openGitHub,
                ),
              ],
            ),
          ),
        ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
