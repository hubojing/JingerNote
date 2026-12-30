import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/utils/data_io.dart';

/// 回归测试：选目录模式不再依赖 permission_handler 的授权标志（部分 ROM 上不可靠），
/// 而是依据「绝对路径是否真正可写」决定数据根。
void main() {
  group('resolvePickResult', () {
    const treeUri = 'content://com.android.externalstorage/ rooted';
    const absPath = '/storage/emulated/0/JingerNoteData';

    test('treeUri 为空时返回 null', () {
      expect(resolvePickResult('', null, false), isNull);
      expect(resolvePickResult(null, null, false), isNull);
    });

    test('绝对路径可写 → 优先返回绝对路径（跨重启稳定路径）', () {
      expect(resolvePickResult(treeUri, absPath, true), absPath);
    });

    test('绝对路径不可写 → 退回 SAF tree URI', () {
      expect(resolvePickResult(treeUri, absPath, false), treeUri);
    });

    test('无绝对路径（非主存储） → 退回 SAF tree URI', () {
      expect(resolvePickResult(treeUri, null, false), treeUri);
    });
  });
}
