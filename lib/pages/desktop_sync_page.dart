import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:jingernote/services/desktop_sync_server.dart';

/// 电脑端同步页：启动局域网服务器并显示二维码，手机扫码即可双向同步。
class DesktopSyncPage extends StatefulWidget {
  const DesktopSyncPage({super.key});

  @override
  State<DesktopSyncPage> createState() => _DesktopSyncPageState();
}

class _DesktopSyncPageState extends State<DesktopSyncPage> {
  bool _starting = true;
  String? _error;
  String _address = '';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final error = await DesktopSyncServer.start();
    if (!mounted) return;
    setState(() {
      _starting = false;
      _error = error;
      _address = DesktopSyncServer.address;
    });
  }

  Future<void> _stop() async {
    await DesktopSyncServer.stop();
    if (!mounted) return;
    setState(() {
      _address = '';
    });
    // 关闭本页
    Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    // 离开页面时停掉服务器，避免端口一直占用
    DesktopSyncServer.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('与手机同步'),
        backgroundColor: scheme.inversePrimary,
        actions: [
          if (!_starting && _error == null)
            IconButton(
              icon: const Icon(LucideIcons.square),
              tooltip: '停止同步服务',
              onPressed: _stop,
            ),
        ],
      ),
      body: _starting
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildError(scheme)
              : _buildQr(scheme),
    );
  }

  Widget _buildError(ColorScheme scheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.alertCircle, size: 56, color: scheme.error),
            const SizedBox(height: 16),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _starting = true;
                  _error = null;
                });
                _start();
              },
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQr(ColorScheme scheme) {
    final warning = DesktopSyncServer.discoveryWarning;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        children: [
          if (warning != null)
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.alertTriangle,
                        color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        warning,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (warning != null) const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: QrImageView(
                      data: _address,
                      size: 220,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '用手机 JingerNote 扫描此二维码',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    _address,
                    style: TextStyle(
                      fontSize: 14,
                      color: scheme.primary,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('同步步骤',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  SizedBox(height: 12),
                  Text('1. 确保手机与电脑连接同一 Wi-Fi'),
                  SizedBox(height: 8),
                  Text('2. 手机打开「同步到电脑」→ 点击「扫描二维码」'),
                  SizedBox(height: 8),
                  Text('3. 扫描上方二维码后，选择「发送数据到电脑」'
                      '或「从电脑获取数据」即可双向同步'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
