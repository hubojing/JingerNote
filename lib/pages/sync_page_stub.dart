import 'package:flutter/material.dart';

/// 同步页面的占位实现
/// 在非 Web 平台显示提示信息
class WebSyncPage extends StatelessWidget {
  const WebSyncPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('与手机同步'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: const Center(
        child: Text('此功能仅在 Web 平台可用'),
      ),
    );
  }
}
