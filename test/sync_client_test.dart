import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/diary_service.dart';
import 'package:jingernote/services/sync_client.dart';

import 'helpers/mock_path_provider.dart';

/// SyncClient 单元测试。
///
/// 通过注入 [SyncTransport] 模拟电脑端同步服务——flutter_test 环境下
/// `HttpClient` 的真实连接会被框架拦截（返回空响应），因此不走真实网络。
void main() {
  late Directory origDir;
  late Directory tempDocs;
  late Directory tempHome;
  late Directory rootDir;

  /// 记录发出的请求，便于断言调用顺序与路径。
  final log = <String>[];
  final remoteDiaries = <Map<String, dynamic>>[];

  Diary diary(String uuid, {String title = '标题'}) => Diary(
        id: uuid.hashCode,
        uuid: uuid,
        title: title,
        content: '内容-$uuid',
        date: '2026-09-13',
      );

  SyncTransport fakeTransport({
    String status = 'ok',
    bool pushFails = false,
  }) {
    return (uri, {method = 'GET', body}) async {
      log.add('${method.toUpperCase()} ${uri.path}');
      switch (uri.path) {
        case '/api/sync/status':
          return jsonEncode({'status': status});
        case '/api/sync/push':
          if (pushFails) {
            return jsonEncode({'success': false, 'error': '电脑拒绝接收'});
          }
          final data = jsonDecode(body!) as Map<String, dynamic>;
          return jsonEncode({
            'success': true,
            'count': (data['diaries'] as List).length,
          });
        case '/api/sync/web-data':
          return jsonEncode({'diaries': remoteDiaries});
        default:
          return '{}';
      }
    };
  }

  setUp(() {
    origDir = Directory.current;
    tempDocs = Directory.systemTemp.createTempSync('jn_sc_docs_');
    tempHome = Directory.systemTemp.createTempSync('jn_sc_home_');
    rootDir = Directory.systemTemp.createTempSync('jn_sc_root_');
    Directory.current = tempHome;
    mockPathProvider(tempDocs.path);
    DiaryService.resetForTest(rootDirectory: rootDir.path);
    log.clear();
    remoteDiaries.clear();
  });

  tearDown(() {
    Directory.current = origDir;
    DiaryService.resetForTest();
    for (final d in [rootDir, tempHome, tempDocs]) {
      try {
        d.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  const url = 'http://192.168.1.10:8080';

  group('pushDiaries', () {
    test('上传本机日记并返回条数', () async {
      await DiaryService.addDiary(diary('u1'));
      await DiaryService.addDiary(diary('u2'));

      final r = await SyncClient.pushDiaries(url, transport: fakeTransport());

      expect(r.success, isTrue);
      expect(r.pushed, 2);
      expect(r.message, contains('2'));
      expect(log, contains('GET /api/sync/status'));
      expect(log, contains('POST /api/sync/push'));
    });

    test('地址为空时直接失败并给出提示', () async {
      final r = await SyncClient.pushDiaries('', transport: fakeTransport());
      expect(r.success, isFalse);
      expect(r.message, contains('电脑地址'));
      expect(log, isEmpty, reason: '不应发起任何请求');
    });

    test('电脑端服务未就绪时报可读错误', () async {
      await DiaryService.addDiary(diary('u1'));
      final r = await SyncClient.pushDiaries(
        url,
        transport: fakeTransport(status: 'down'),
      );
      expect(r.success, isFalse);
      expect(r.message, contains('服务未就绪'));
    });

    test('电脑端拒绝接收时带上对方的错误信息', () async {
      await DiaryService.addDiary(diary('u1'));
      final r = await SyncClient.pushDiaries(
        url,
        transport: fakeTransport(pushFails: true),
      );
      expect(r.success, isFalse);
      expect(r.message, contains('电脑拒绝接收'));
    });

    test('本机没有日记不算失败（仍要继续拉取）', () async {
      final r = await SyncClient.pushDiaries(url, transport: fakeTransport());
      expect(r.success, isTrue);
      expect(r.pushed, 0);
      expect(r.message, contains('本机暂无日记'));
    });

    test('网络异常转成失败结果而不是抛出', () async {
      await DiaryService.addDiary(diary('u1'));
      final r = await SyncClient.pushDiaries(url, transport: (uri,
              {method = 'GET', body}) async {
        throw const SocketException('连接被拒绝');
      });
      expect(r.success, isFalse);
      expect(r.message, contains('同步失败'));
    });
  });

  group('pullDiaries', () {
    test('merge：只补充本地没有的日记（按 uuid 去重）', () async {
      await DiaryService.addDiary(diary('u1'));
      remoteDiaries.addAll([diary('u1').toMap(), diary('u2').toMap()]);

      final r = await SyncClient.pullDiaries(url, transport: fakeTransport());

      expect(r.success, isTrue);
      expect(r.pulled, 1, reason: 'u1 本地已有，只应导入 u2');
      final all = await DiaryService.getDiaries();
      expect(all.map((d) => d.uuid).toSet(), {'u1', 'u2'});
    });

    test('replace：清空本地后完全以电脑端为准', () async {
      await DiaryService.addDiary(diary('u1'));
      remoteDiaries.addAll([diary('u2').toMap()]);

      final r = await SyncClient.pullDiaries(
        url,
        mode: 'replace',
        transport: fakeTransport(),
      );

      expect(r.success, isTrue);
      expect(r.pulled, 1);
      final all = await DiaryService.getDiaries();
      expect(all.length, 1);
      expect(all.single.uuid, 'u2', reason: '本地 u1 应被清空');
    });

    test('电脑端无数据不算失败', () async {
      final r = await SyncClient.pullDiaries(url, transport: fakeTransport());
      expect(r.success, isTrue);
      expect(r.pulled, 0);
      expect(r.message, contains('电脑端暂无日记'));
    });

    test('返回格式不对时报可读错误', () async {
      final r = await SyncClient.pullDiaries(
        url,
        transport: (uri, {method = 'GET', body}) async => 'not-json',
      );
      expect(r.success, isFalse);
    });
  });

  group('discoverAndSync（一键同步）', () {
    test('未发现电脑时给出可操作的失败提示', () async {
      final r = await SyncClient.discoverAndSync(
        discover: () async => null,
        transport: fakeTransport(),
      );

      expect(r.success, isFalse);
      expect(r.message, contains('未发现'));
      expect(log, isEmpty, reason: '没发现电脑就不该发请求');
    });

    test('发现后双向同步：上传本机 + 合并电脑端', () async {
      await DiaryService.addDiary(diary('u1'));
      remoteDiaries.addAll([diary('u2').toMap()]);

      final statuses = <String>[];
      final r = await SyncClient.discoverAndSync(
        discover: () async => url,
        transport: fakeTransport(),
        onStatus: statuses.add,
      );

      expect(r.success, isTrue);
      expect(r.pushed, 1);
      expect(r.pulled, 1);
      expect(statuses, isNotEmpty, reason: '应回传进度文案');

      final all = await DiaryService.getDiaries();
      expect(all.map((d) => d.uuid).toSet(), {'u1', 'u2'});
    });

    test('发现到电脑但同步失败时如实上报', () async {
      await DiaryService.addDiary(diary('u1'));
      final r = await SyncClient.discoverAndSync(
        discover: () async => url,
        transport: fakeTransport(pushFails: true),
      );
      expect(r.success, isFalse);
      expect(r.message, contains('电脑拒绝接收'));
    });
  });
}
