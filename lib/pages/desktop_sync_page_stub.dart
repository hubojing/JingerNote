import 'package:flutter/material.dart';

/// Web 平台占位：DesktopSyncPage 依赖 dart:io（局域网站服务器），
/// 不能在 Web 编译，故 Web 构建使用本占位（实际页面在 Web 上不会跳转到它）。
class DesktopSyncPage extends StatelessWidget {
  const DesktopSyncPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('此功能仅在桌面端可用')),
    );
  }
}
