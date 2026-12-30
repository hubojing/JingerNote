import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/services/sync_discovery.dart';

void main() {
  test('发现协议常量', () {
    expect(kSyncDiscoveryPort, 18089);
    expect(kSyncDiscoveryMagic, 'JINGERNOTE_DISCOVER_V1');
  });

  test('startDiscoveryResponder 收到信标后回复同步地址', () async {
    const url = 'http://127.0.0.1:8080';
    // 端口用 0 让系统分配空闲端口：UDP 18089 是固定端口，本机若还有另一个
    // JingerNote 实例（Windows 端同步页）在跑，会争抢同一端口导致本测试
    // 收不到自己应答器的回包（系统只把包投递给其中一个 socket）。
    final responder = await startDiscoveryResponder(url, port: 0);
    expect(responder, isNotNull);
    final port = responder!.port;

    final received = Completer<String>();
    final client = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    client.listen((event) {
      if (event == RawSocketEvent.read) {
        final dg = client.receive();
        if (dg != null && !received.isCompleted) {
          received.complete(String.fromCharCodes(dg.data));
        }
      }
    });
    client.send(
      utf8.encode(kSyncDiscoveryMagic),
      InternetAddress.loopbackIPv4,
      port,
    );

    final reply = await received.future.timeout(const Duration(seconds: 3));
    expect(reply, url);

    responder?.close();
    client.close();
  });

  test('discoverSyncServer 不抛异常并在超时内返回', () async {
    final result = await discoverSyncServer(timeout: const Duration(seconds: 1));
    expect(result, isA<String?>());
  });
}
