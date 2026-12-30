import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

/// 局域网同步发现协议常量。
/// 手机在同一 Wi-Fi 下广播 [kSyncDiscoveryMagic]，电脑端同步服务器收到后
/// 回复自己的 HTTP 同步地址，手机即可免手动输入直接同步。
const int kSyncDiscoveryPort = 18089;
const String kSyncDiscoveryMagic = 'JINGERNOTE_DISCOVER_V1';

/// 手机端：在同一 Wi-Fi 下广播发现请求，收集电脑同步服务器的 HTTP 地址。
///
/// 向 `255.255.255.255` 与本地各网卡的子网广播地址（`x.y.z.255`）各发送数次
/// 发现信标，监听应答。返回第一个响应的 `http://...` 地址；超时未找到返回 null。
/// 任何异常都会被吞掉并返回 null，调用方据此回退到扫码/手动连接。
Future<String?> discoverSyncServer({
  Duration timeout = const Duration(seconds: 5),
}) async {
  RawDatagramSocket? socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;

    final found = <String>{};
    final completer = Completer<String?>();
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.complete(found.isNotEmpty ? found.first : null);
      }
    });

    socket.listen((event) {
      if (event == RawSocketEvent.read) {
        final dg = socket!.receive();
        if (dg != null) {
          final msg = String.fromCharCodes(dg.data);
          if (msg.startsWith('http://')) {
            found.add(msg);
            if (!completer.isCompleted) completer.complete(msg);
          }
        }
      }
    });

    final beacon = utf8.encode(kSyncDiscoveryMagic);
    final targets = <InternetAddress>[InternetAddress('255.255.255.255')];
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            targets.add(
              InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'),
            );
          }
        }
      }
    } catch (_) {
      // 无法枚举网卡时仅用全子网广播，仍可工作于多数家庭网络。
    }

    for (var i = 0; i < 5; i++) {
      for (final t in targets) {
        try {
          socket.send(beacon, t, kSyncDiscoveryPort);
        } catch (_) {
          // 单个目标发送失败忽略，继续尝试其它目标。
        }
      }
      await Future.delayed(const Duration(milliseconds: 300));
    }

    final result = await completer.future;
    timer.cancel();
    return result;
  } catch (e) {
    debugPrint('发现同步服务器失败: $e');
    return null;
  } finally {
    socket?.close();
  }
}

/// 电脑端：启动 UDP 发现应答器。收到 [kSyncDiscoveryMagic] 信标即把
/// [respondUrl]（即本机 HTTP 同步地址）回复给发起方。
///
/// 返回 socket 句柄，停止同步服务时调用其 `close()` 即可；若端口被占用等
/// 原因启动失败，返回 null（不影响二维码手动同步）。
///
/// [port] 可覆盖默认发现端口，仅供测试传入独立端口，避免与本机已在运行的
/// JingerNote 实例争抢同一个 UDP 端口（生产代码保持默认即可）。
Future<RawDatagramSocket?> startDiscoveryResponder(
  String respondUrl, {
  int port = kSyncDiscoveryPort,
}) async {
  try {
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
    );
    // 开启广播发送能力：电脑端会周期性对外广播自身地址，
    // 即使手机的单次发现请求丢包，也能在监听窗口内被手机收到。
    socket.broadcastEnabled = true;
    socket.listen((event) {
      if (event == RawSocketEvent.read) {
        final dg = socket.receive();
        if (dg != null) {
          final msg = String.fromCharCodes(dg.data);
          if (msg == kSyncDiscoveryMagic) {
            try {
              socket.send(utf8.encode(respondUrl), dg.address, dg.port);
            } catch (_) {
              // 回复失败忽略，等待下一次信标。
            }
          }
        }
      }
    });
    return socket;
  } catch (e) {
    debugPrint('启动发现应答器失败（不影响二维码同步）: $e');
    return null;
  }
}
