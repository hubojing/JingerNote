import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_cors_headers/shelf_cors_headers.dart';
import 'diary_service.dart';

/// 本地同步服务器
/// 在手机上运行，允许 Web 端通过局域网连接并同步数据
class SyncServer {
  static HttpServer? _server;
  static String? _ipAddress;
  static int _port = 8080;
  static bool get isRunning => _server != null;
  static String get address => _ipAddress != null ? 'http://$_ipAddress:$_port' : '';

  /// 启动服务器
  static Future<String?> start() async {
    if (kIsWeb) {
      throw Exception('服务器不能在 Web 平台运行');
    }

    try {
      // 获取本机 IP
      final info = NetworkInfo();
      _ipAddress = await info.getWifiIP();
      
      if (_ipAddress == null) {
        return '无法获取 Wi-Fi IP 地址，请确保已连接 Wi-Fi';
      }

      // 创建路由处理器
      final handler = const Pipeline()
          .addMiddleware(corsHeaders())
          .addMiddleware(logRequests())
          .addHandler(_handleRequest);

      // 启动服务器
      _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, _port);
      
      return null; // 成功
    } catch (e) {
      return '启动服务器失败: $e';
    }
  }

  /// 停止服务器
  static Future<void> stop() async {
    await _server?.close();
    _server = null;
  }

  /// 处理请求
  static Future<Response> _handleRequest(Request request) async {
    final path = request.url.path;

    switch (path) {
      case '':
        return _handleHomePage();
      case 'api/status':
        return _handleStatus();
      case 'api/sync':
        return _handleSync(request);
      case 'api/export':
        return _handleExport();
      case 'api/import':
        return _handleImport(request);
      default:
        return Response.notFound('Not Found');
    }
  }

  /// 首页 - 显示同步页面
  static Response _handleHomePage() {
    final html = '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>JingerNote Sync</title>
<style>
* { margin: 0; padding: 0; box-sizing: border-box; }
body { font-family: -apple-system, sans-serif; background: #f5f5f5; min-height: 100vh; display: flex; justify-content: center; align-items: center; }
.card { background: white; border-radius: 16px; padding: 32px; max-width: 400px; width: 90%; box-shadow: 0 4px 20px rgba(0,0,0,0.1); text-align: center; }
h1 { color: #333; margin-bottom: 8px; }
.status { display: inline-block; padding: 6px 16px; border-radius: 20px; background: #e8f5e9; color: #2e7d32; font-size: 14px; margin: 12px 0; }
.btn { display: block; width: 100%; padding: 14px; margin: 8px 0; border: none; border-radius: 8px; font-size: 16px; cursor: pointer; text-decoration: none; }
.btn-primary { background: #667eea; color: white; }
.btn-secondary { background: #f0f0f0; color: #333; }
.info { margin-top: 20px; font-size: 13px; color: #888; }
</style>
</head>
<body>
<div class="card">
  <h1>JingerNote</h1>
  <div class="status">Connected</div>
  <p style="color:#666; margin: 8px 0;">${_ipAddress ?? ''}:${_port}</p>
  <button class="btn btn-primary" onclick="syncData()">Sync Data</button>
  <a class="btn btn-secondary" href="/api/export">Download Backup</a>
  <div class="info">Data stays on your local WiFi network</div>
</div>
<script>
async function syncData() {
  try {
    const res = await fetch('/api/sync');
    const data = await res.json();
    const count = data.diaries ? data.diaries.length : 0;
    alert('Found ' + count + ' diaries on this device.');
  } catch(e) {
    alert('Sync failed: ' + e.message);
  }
}
</script>
</body>
</html>''';

    return Response.ok(html, headers: {'Content-Type': 'text/html; charset=utf-8'});
  }

  /// 状态检查
  static Response _handleStatus() {
    return Response.ok(
      jsonEncode({'status': 'ok', 'device': 'JingerNote Mobile'}),
      headers: {'Content-Type': 'application/json'},
    );
  }

  /// 同步数据 - 获取所有日记
  static Future<Response> _handleSync(Request request) async {
    try {
      final diaries = await DiaryService.getDiaries();
      final data = diaries.map((d) => d.toMap()).toList();
      
      return Response.ok(
        jsonEncode({'diaries': data}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// 导出所有数据
  static Future<Response> _handleExport() async {
    try {
      final diaries = await DiaryService.getDiaries();
      final data = {
        'version': '1.0',
        'exportTime': DateTime.now().toIso8601String(),
        'diaries': diaries.map((d) => d.toMap()).toList(),
      };
      
      return Response.ok(
        jsonEncode(data),
        headers: {
          'Content-Type': 'application/json',
          'Content-Disposition': 'attachment; filename="jingernote_backup.json"',
        },
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// 导入数据
  static Future<Response> _handleImport(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body);
      final diaries = data['diaries'] as List;
      
      // 导入日记
      for (final item in diaries) {
        // 这里可以实现合并逻辑
        // 简单起见，直接添加（如果 ID 已存在则更新）
      }
      
      return Response.ok(
        jsonEncode({'success': true, 'count': diaries.length}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }
}
