import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:jingernote/utils/data_io.dart';

void main() {
  group('classifyAndroidStorage (安卓保存目录授权判断)', () {
    test('已授予 -> granted', () {
      expect(
        classifyAndroidStorage(PermissionStatus.granted),
        AndroidStorageNeed.granted,
      );
    });

    test('受限(restricted, 即安卓11以下) -> legacyStorage', () {
      // 安卓 11 以下 manageExternalStorage 恒为 restricted，
      // 此时应走普通存储权限而非 MANAGE 设置页。
      expect(
        classifyAndroidStorage(PermissionStatus.restricted),
        AndroidStorageNeed.legacyStorage,
      );
    });

    test('拒绝(denied, 安卓11+) -> manageSettings', () {
      expect(
        classifyAndroidStorage(PermissionStatus.denied),
        AndroidStorageNeed.manageSettings,
      );
    });

    test('永久拒绝(permanentlyDenied, 安卓11+) -> manageSettings', () {
      expect(
        classifyAndroidStorage(PermissionStatus.permanentlyDenied),
        AndroidStorageNeed.manageSettings,
      );
    });

    test('有限(limited) -> manageSettings', () {
      expect(
        classifyAndroidStorage(PermissionStatus.limited),
        AndroidStorageNeed.manageSettings,
      );
    });
  });
}
