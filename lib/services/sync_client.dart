import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import '../models/diary.dart';
import 'diary_service.dart';
import 'sync_discovery.dart';

/// 一次同步操作的结果。
class SyncResult {
  final bool success;

  /// 面向用户的中文结果描述（失败时是可直接展示的原因）。
  final String message;

  /// 上传到电脑的日记条数。
  final int pushed;

  /// 从电脑合并到本地的日记条数。
  final int pulled;

  const SyncResult({
    required this.success,
    required this.message,
    this.pushed = 0,
    this.pulled = 0,
  });
}

/// 同步用的最小 HTTP 传输抽象：`(uri, method, body) -> 响应体文本`。
///
/// 抽出来是为了**可测**：flutter_test 环境下 `HttpClient` 发出的真实连接会失败
/// （框架会拦截并告警），因此测试注入假实现即可覆盖全部同步逻辑。
typedef SyncTransport = Future<String> Function(
  Uri uri, {
  String method,
  String? body,
});

/// 手机端同步客户端：封装「推送 / 拉取 / 一键发现并双向同步」的纯逻辑。
///
/// 与 UI 解耦（不依赖 BuildContext），因此同步中心可以只用一个按钮直接调用，
/// 不必跳转到堆满卡片的同步主页。
class SyncClient {
  SyncClient._();

  /// 默认传输：走 dart:io 的 HttpClient。
  static Future<String> defaultTransport(
    Uri uri, {
    String method = 'GET',
    String? body,
  }) async {
    final client = HttpClient();
    try {
      final req = method == 'POST'
          ? await client.postUrl(uri)
          : await client.getUrl(uri);
      if (body != null) {
        req.headers.set('Content-Type', 'application/json');
        req.write(body);
      }
      final res = await req.close();
      return await res.transform(utf8.decoder).join();
    } finally {
      client.close();
    }
  }

  /// 把本机日记推送到电脑。
  static Future<SyncResult> pushDiaries(
    String serverUrl, {
    SyncTransport? transport,
  }) async {
    final url = serverUrl.trim();
    if (url.isEmpty) {
      return const SyncResult(success: false, message: '请输入电脑地址或扫描二维码');
    }
    final send = transport ?? defaultTransport;

    try {
      final uri = Uri.parse(url);

      // 1. 探测电脑端服务是否就绪
      final statusBody = await send(uri.replace(path: '/api/sync/status'));
      final statusData = jsonDecode(statusBody);
      if (statusData is! Map || statusData['status'] != 'ok') {
        return const SyncResult(success: false, message: '电脑端服务未就绪');
      }

      // 2. 读取本机日记
      final diaries = await DiaryService.getDiaries();
      if (diaries.isEmpty) {
        // 本机没有数据不算失败，仍要继续拉取电脑端数据。
        return const SyncResult(success: true, message: '本机暂无日记', pushed: 0);
      }

      final data = {
        'version': '1.0',
        'exportTime': DateTime.now().toIso8601String(),
        'diaries': diaries.map((d) => d.toMap()).toList(),
      };

      // 3. 推送
      final pushBody = await send(
        uri.replace(path: '/api/sync/push'),
        method: 'POST',
        body: jsonEncode(data),
      );
      final pushData = jsonDecode(pushBody);

      if (pushData is! Map || pushData['success'] != true) {
        final err = pushData is Map ? (pushData['error'] ?? '推送失败') : '推送失败';
        return SyncResult(success: false, message: '$err');
      }
      final count =
          pushData['count'] is int ? pushData['count'] as int : diaries.length;
      return SyncResult(
        success: true,
        message: '已上传 $count 条日记到电脑',
        pushed: count,
      );
    } catch (e) {
      debugPrint('[SyncClient] 推送失败: $e');
      return SyncResult(success: false, message: '同步失败: $e');
    }
  }

  /// 从电脑拉取日记并按 [mode] 导入：'merge' 合并（默认）/ 'replace' 替换。
  static Future<SyncResult> pullDiaries(
    String serverUrl, {
    String mode = 'merge',
    SyncTransport? transport,
  }) async {
    final url = serverUrl.trim();
    if (url.isEmpty) {
      return const SyncResult(success: false, message: '请输入电脑地址或扫描二维码');
    }
    final send = transport ?? defaultTransport;

    try {
      final uri = Uri.parse(url);

      // 1. 探测
      await send(uri.replace(path: '/api/sync/status'));

      // 2. 拉取电脑端数据
      final dataBody = await send(uri.replace(path: '/api/sync/web-data'));
      final webData = jsonDecode(dataBody);

      final rawList = webData is Map ? webData['diaries'] : null;
      if (rawList is! List) {
        return const SyncResult(success: false, message: '电脑端返回的数据格式不正确');
      }
      final remote = rawList
          .whereType<Map>()
          .map((item) => Diary.fromMap(Map<String, dynamic>.from(item)))
          .toList();

      if (remote.isEmpty) {
        // 电脑端没有数据不算失败。
        return const SyncResult(success: true, message: '电脑端暂无日记', pulled: 0);
      }

      if (mode == 'replace') {
        await DiaryService.clearAllDiaries();
      }

      // 3. 按 uuid 去重导入
      final localUuids =
          (await DiaryService.getDiaries()).map((d) => d.uuid).toSet();
      var added = 0;
      for (final diary in remote) {
        if (mode == 'replace' || !localUuids.contains(diary.uuid)) {
          await DiaryService.addDiary(diary);
          added++;
        }
      }

      return SyncResult(
        success: true,
        message: '已从电脑导入 $added 条日记',
        pulled: added,
      );
    } catch (e) {
      debugPrint('[SyncClient] 拉取失败: $e');
      return SyncResult(success: false, message: '同步失败: $e');
    }
  }

  /// 双向同步：先上传本机日记，再从电脑合并回本机。
  static Future<SyncResult> syncBoth(
    String serverUrl, {
    SyncTransport? transport,
    void Function(String)? onStatus,
  }) async {
    final url = serverUrl.trim();
    if (url.isEmpty) {
      return const SyncResult(success: false, message: '请输入电脑地址或扫描二维码');
    }

    onStatus?.call('正在上传本机日记…');
    final push = await pushDiaries(url, transport: transport);

    onStatus?.call('正在合并电脑日记…');
    final pull = await pullDiaries(url, mode: 'merge', transport: transport);

    if (!push.success) {
      return SyncResult(success: false, message: push.message);
    }
    if (!pull.success) {
      return SyncResult(success: false, message: pull.message);
    }

    return SyncResult(
      success: true,
      pushed: push.pushed,
      pulled: pull.pulled,
      message: '同步完成：上传 ${push.pushed} 条，下载 ${pull.pulled} 条',
    );
  }

  /// 同一 Wi-Fi 下一键同步：先局域网发现电脑，找到后直接双向同步。
  ///
  /// [discover] 可注入（测试用），默认走 [discoverSyncServer]；
  /// [onStatus] 用于向 UI 回传进度文案。
  static Future<SyncResult> discoverAndSync({
    Duration timeout = const Duration(seconds: 5),
    Future<String?> Function()? discover,
    SyncTransport? transport,
    void Function(String)? onStatus,
  }) async {
    final find = discover ?? (() => discoverSyncServer(timeout: timeout));

    onStatus?.call('正在同一 Wi-Fi 下搜索电脑…');
    final url = await find();
    if (url == null || url.isEmpty) {
      return const SyncResult(
        success: false,
        message: '未发现同一 Wi-Fi 下的电脑。请确认电脑已打开「与手机同步」页面，'
            '或改用扫码连接。',
      );
    }

    onStatus?.call('已发现电脑，开始同步…');
    return syncBoth(url, transport: transport, onStatus: onStatus);
  }
}
