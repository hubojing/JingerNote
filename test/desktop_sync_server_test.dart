import 'package:flutter_test/flutter_test.dart';

import 'package:jingernote/models/diary.dart';
import 'package:jingernote/services/desktop_sync_server.dart';

Diary _d(int id, String uuid, {String content = 'c'}) =>
    Diary(id: id, uuid: uuid, title: 't', content: content, date: '2024-01-01');

void main() {
  group('DesktopSyncServer.mergeDiaries', () {
    test('相同 uuid 覆盖本地（保留本地 id），added=0', () {
      final local = [_d(1, 'a', content: 'old')];
      final incoming = [_d(999, 'a', content: 'new')];
      final (merged, added) = DesktopSyncServer.mergeDiaries(local, incoming);

      expect(merged.length, 1);
      expect(added, 0);
      expect(merged.first.id, 1, reason: '应保留本地 id，避免误覆盖其他日记');
      expect(merged.first.content, 'new', reason: '内容应被远端覆盖');
    });

    test('不同 uuid 新增，added 计数正确', () {
      final local = [_d(1, 'a')];
      final incoming = [_d(2, 'b'), _d(3, 'c')];
      final (merged, added) = DesktopSyncServer.mergeDiaries(local, incoming);

      expect(merged.length, 3);
      expect(added, 2);
    });

    test('incoming 内重复 uuid 不产生重复条目', () {
      final local = <Diary>[];
      final incoming = [_d(1, 'x'), _d(2, 'x')]; // 同一 uuid 出现两次
      final (merged, added) = DesktopSyncServer.mergeDiaries(local, incoming);

      expect(merged.length, 1);
      expect(added, 1);
    });

    test('空 incoming 不改变本地，added=0', () {
      final local = [_d(1, 'a'), _d(2, 'b')];
      final (merged, added) = DesktopSyncServer.mergeDiaries(local, []);

      expect(merged.length, 2);
      expect(added, 0);
    });

    test('本地与 incoming 的 uuid 无交集时全部新增', () {
      final local = [_d(1, 'a')];
      final incoming = [_d(2, 'b'), _d(3, 'c'), _d(4, 'd')];
      final (merged, added) = DesktopSyncServer.mergeDiaries(local, incoming);

      expect(merged.length, 4);
      expect(added, 3);
    });
  });

  group('DesktopSyncServer 状态', () {
    test('未启动时 address 为空、isRunning 为 false', () {
      expect(DesktopSyncServer.address, '');
      expect(DesktopSyncServer.isRunning, isFalse);
    });
  });
}
