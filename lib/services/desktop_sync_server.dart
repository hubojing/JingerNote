import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_cors_headers/shelf_cors_headers.dart';

import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/services/sync_discovery.dart';

/// 电脑端（桌面 App）同步服务器。
/// 手机端 SyncPage 作为客户端，扫描本服务器显示的二维码（地址）后连接，
/// 通过 /api/sync/push 把手机日记推过来、通过 /api/sync/web-data 把电脑日记拉过去。
class DesktopSyncServer {
  static HttpServer? _server;
  static RawDatagramSocket? _discoverySocket;
  static Timer? _discoveryAnnouncer;

  /// 局域网自动发现是否可用。若 UDP 发现应答器绑定失败（端口被占用 /
  /// 被系统防火墙拦截），此处会有提示，供二维码页告知用户改用手动扫码。
  static String? discoveryWarning;
  static String? _ipAddress;
  static const int port = 8080;

  static bool get isRunning => _server != null;

  /// 供二维码展示的连接地址，例如 http://192.168.1.10:8080
  static String get address =>
      _ipAddress != null ? 'http://$_ipAddress:$port' : '';

  /// 合并逻辑（纯函数，便于单元测试）。
  /// [incoming] 按 uuid 合并进 [local]：uuid 已存在则覆盖（保留本地 id），
  /// 否则新增。返回 (合并后列表, 新增条数)。
  static (List<Diary>, int) mergeDiaries(
    List<Diary> local,
    List<Diary> incoming,
  ) {
    final byUuid = <String, Diary>{for (final d in local) d.uuid: d};
    final merged = List<Diary>.from(local);
    int added = 0;

    for (final d in incoming) {
      final existing = byUuid[d.uuid];
      if (existing != null) {
        final updated = d.copyWith(id: existing.id);
        final idx = merged.indexWhere((x) => x.uuid == d.uuid);
        if (idx != -1) merged[idx] = updated;
        byUuid[d.uuid] = updated;
      } else {
        merged.add(d);
        byUuid[d.uuid] = d;
        added++;
      }
    }
    return (merged, added);
  }

  /// 启动服务器。返回 null 表示成功；否则返回错误描述。
  static Future<String?> start() async {
    if (kIsWeb) {
      return '服务器不能在 Web 平台运行';
    }
    if (_server != null) return null;

    _ipAddress = await _getLocalIp();
    if (_ipAddress == null) {
      return '无法获取局域网 IP，请确认电脑已连接 Wi-Fi/局域网';
    }

    try {
      final handler = const Pipeline()
          .addMiddleware(corsHeaders())
          .addMiddleware(logRequests())
          .addHandler(_handleRequest);

      _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
      // 同时启动局域网发现应答器：手机在同一 Wi-Fi 下可免手动输入地址直接同步。
      _discoverySocket = await startDiscoveryResponder(address);
      if (_discoverySocket == null) {
        // 应答器启动失败不影响二维码手动同步，但自动发现将不可用，需提示用户。
        discoveryWarning = '局域网自动发现未启用（UDP 端口 $kSyncDiscoveryPort '
            '可能被占用或被防火墙拦截），请改用「扫码连接电脑」。';
      } else {
        discoveryWarning = null;
        // 周期性广播自身地址，提升手机在丢包 / AP 隔离网络下的发现成功率。
        final subnet = _subnetBroadcast(_ipAddress!);
        if (subnet != null) {
          _discoveryAnnouncer?.cancel();
          _discoveryAnnouncer = Timer.periodic(const Duration(seconds: 2), (_) {
            try {
              _discoverySocket
                  ?.send(utf8.encode(address), subnet, kSyncDiscoveryPort);
            } catch (_) {
              // 广播失败忽略，等待下一次。
            }
          });
        }
      }
      return null;
    } catch (e) {
      return '启动同步服务器失败: $e';
    }
  }

  /// 停止服务器
  static Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _discoveryAnnouncer?.cancel();
    _discoveryAnnouncer = null;
    try {
      _discoverySocket?.close();
    } catch (_) {
      // 忽略关闭异常。
    }
    _discoverySocket = null;
  }

  static Future<Response> _handleRequest(Request request) async {
    final path = request.url.path;
    switch (path) {
      case 'api/sync/status':
        return _handleStatus();
      case 'api/sync/web-data':
        return await _handleWebData();
      case 'api/sync/push':
        return await _handlePush(request);
      default:
        return Response.notFound('Not Found');
    }
  }

  static Response _handleStatus() => Response.ok(
        jsonEncode({'status': 'ok', 'device': 'JingerNote Desktop'}),
        headers: {'Content-Type': 'application/json'},
      );

  /// 手机「从电脑获取数据」时，返回电脑端全部日记
  static Future<Response> _handleWebData() async {
    try {
      final diaries = await DiaryService.getDiaries();
      final data = {
        'version': '1.0',
        'diaries': diaries.map((d) => d.toMap()).toList(),
      };
      return Response.ok(
        jsonEncode(data),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// 手机「发送数据到电脑」时，接收并合并进电脑端
  static Future<Response> _handlePush(Request request) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final list = (data['diaries'] as List?) ?? [];
      final incoming = list
          .map((e) => Diary.fromMap(Map<String, dynamic>.from(e as Map)))
          .toList();

      final local = await DiaryService.getDiaries();
      final (merged, added) = mergeDiaries(local, incoming);

      // DiaryService 按 id upsert，逐条写回即可（合并时已处理 uuid 去重）
      for (final d in merged) {
        await DiaryService.updateDiary(d);
      }

      return Response.ok(
        jsonEncode({'success': true, 'count': merged.length, 'added': added}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// 由本机 IPv4 推导子网广播地址（如 192.168.1.10 → 192.168.1.255）。
  /// 用于周期性对外广播自身同步地址，提升手机自动发现的成功率。
  static InternetAddress? _subnetBroadcast(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    try {
      return InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255');
    } catch (_) {
      return null;
    }
  }

  /// 通过 dart:io 获取本机局域网 IPv4 地址（跳过回环与链路本地地址）
  static Future<String?> _getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (!ip.startsWith('169.254.')) return ip;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }
}
