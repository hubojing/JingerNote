import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:jingernote/pages/sync_page.dart';
import 'package:jingernote/pages/web_sync_page.dart'
    if (dart.library.io) 'package:jingernote/pages/sync_page_stub.dart';
import 'package:jingernote/pages/desktop_sync_page.dart'
    if (dart.library.html) 'package:jingernote/pages/desktop_sync_page_stub.dart';
import 'package:jingernote/services/sync_client.dart';

/// 同步中心：聚合「同 Wi-Fi 下手机↔电脑双向同步」入口。
/// 根据平台智能路由到电脑服务器 / 手机扫码 / Web 同步。
///
/// 手机端主按钮就是「一键同步」：**点击即在当前页完成局域网发现 + 双向同步**，
/// 不再跳转到堆满卡片的功能页（用户明确要求「点一下就开始同步」）。
class SyncCenterPage extends StatefulWidget {
  const SyncCenterPage({
    super.key,
    this.autoSyncRunner,
  });

  /// 一键同步执行器；测试注入以避免真实网络/UDP。
  /// 为 null 时使用 [SyncClient.discoverAndSync]。
  final Future<SyncResult> Function(void Function(String) onStatus)?
      autoSyncRunner;

  @override
  State<SyncCenterPage> createState() => _SyncCenterPageState();
}

class _SyncCenterPageState extends State<SyncCenterPage> {
  bool _syncing = false;
  String? _status;
  bool? _success;

  bool get _isDesktop {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux;
  }

  /// 一键同步：全程停留在当前页，只更新状态文案。
  Future<void> _runAutoSync() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _status = '正在同一 Wi-Fi 下搜索电脑…';
      _success = null;
    });

    final run = widget.autoSyncRunner ??
        (onStatus) => SyncClient.discoverAndSync(onStatus: onStatus);

    final result = await run((s) {
      if (mounted) setState(() => _status = s);
    });

    if (!mounted) return;
    setState(() {
      _syncing = false;
      _status = result.message;
      _success = result.success;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const isWeb = kIsWeb;
    final isDesktop = _isDesktop;
    final isMobile = !isWeb && !isDesktop;

    final IconData heroIcon;
    final String heroTitle;
    final String heroDesc;

    if (isWeb) {
      heroIcon = LucideIcons.wifi;
      heroTitle = '与手机同步';
      heroDesc = '在浏览器中启动同步服务，手机扫码即可双向同步日记。';
    } else if (isDesktop) {
      heroIcon = LucideIcons.laptop;
      heroTitle = '启动电脑服务器';
      heroDesc = '电脑端显示二维码，手机扫码后两边日记双向同步。';
    } else {
      heroIcon = LucideIcons.refreshCw;
      heroTitle = '同 Wi-Fi 同步';
      heroDesc = '手机与电脑连同一个 Wi-Fi，点击下方按钮即可自动发现并双向同步，'
          '无需扫码、无需输入地址。';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('同步')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [scheme.primary, scheme.primaryContainer],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(heroIcon, size: 34, color: scheme.onPrimary),
                const SizedBox(height: 14),
                Text(
                  heroTitle,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  heroDesc,
                  style: TextStyle(
                    fontSize: 14,
                    color: scheme.onPrimary.withOpacity(0.85),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                // 手机端：单按钮直接开同步；电脑/Web：跳到对应页面。
                if (isMobile)
                  _buildMobileActions(scheme)
                else
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.onPrimary,
                        foregroundColor: scheme.primary,
                      ),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              isWeb ? const WebSyncPage() : const DesktopSyncPage(),
                        ),
                      ),
                      icon: const Icon(LucideIcons.qrCode),
                      label: const Text(isWeb ? '开始同步' : '显示二维码'),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const _StepCard(
            index: 1,
            icon: LucideIcons.wifi,
            title: '确保同一 Wi-Fi',
            desc: '手机和电脑连接到同一个局域网。',
          ),
          _StepCard(
            index: 2,
            icon: LucideIcons.qrCode,
            title: isDesktop ? '电脑显示二维码' : '手机扫码',
            desc: isDesktop
                ? '点击上方按钮，电脑会生成连接二维码。'
                : '不方便自动发现时，可用扫码连接电脑。',
          ),
          const _StepCard(
            index: 3,
            icon: LucideIcons.refreshCw,
            title: '双向同步',
            desc: '两边日记按唯一 ID 自动合并，无需手动处理。',
          ),
        ],
      ),
    );
  }

  /// 手机端操作区：主按钮一键同步（原地执行，不跳页）+ 扫码作为备选。
  Widget _buildMobileActions(ColorScheme scheme) {
    final statusColor = _success == null
        ? scheme.onPrimary
        : (_success! ? scheme.onPrimary : scheme.errorContainer);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.onPrimary,
            foregroundColor: scheme.primary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          onPressed: _syncing ? null : _runAutoSync,
          icon: _syncing
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.primary,
                  ),
                )
              : const Icon(LucideIcons.refreshCw),
          label: Text(_syncing ? '正在同步…' : '一键同步'),
        ),
        if (_status != null) ...[
          const SizedBox(height: 12),
          if (_syncing)
            LinearProgressIndicator(
              color: scheme.onPrimary,
              backgroundColor: scheme.onPrimary.withOpacity(0.25),
            ),
          const SizedBox(height: 8),
          Text(
            _status!,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: statusColor,
            ),
          ),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.onPrimary,
            side: BorderSide(color: scheme.onPrimary.withOpacity(0.5)),
          ),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const SyncPage(autoOpenScanner: true),
            ),
          ),
          icon: const Icon(LucideIcons.qrCode),
          label: const Text('扫码连接电脑'),
        ),
      ],
    );
  }
}

class _StepCard extends StatelessWidget {
  final int index;
  final IconData icon;
  final String title;
  final String desc;

  const _StepCard({
    required this.index,
    required this.icon,
    required this.title,
    required this.desc,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.surfaceVariant,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Icon(icon, size: 20, color: scheme.primary),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(desc,
                    style: TextStyle(
                        fontSize: 13, color: scheme.onSurfaceVariant, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
