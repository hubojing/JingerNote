import 'package:flutter_test/flutter_test.dart';
import 'package:jingernote/services/diary_service.dart';

void main() {
  group('DiaryService.isSamePhysicalDir', () {
    test('相同绝对路径（末尾斜杠差异）视为同一', () {
      expect(
        DiaryService.isSamePhysicalDir(
          '/storage/emulated/0/JingerNoteData',
          '/storage/emulated/0/JingerNoteData/',
        ),
        isTrue,
      );
    });

    test('Windows 反斜杠与正斜杠归一化后一致', () {
      expect(
        DiaryService.isSamePhysicalDir(
          r'K:\JingerNote数据',
          r'K:\JingerNote数据\',
        ),
        isTrue,
      );
    });

    test('不同文件夹视为不同', () {
      expect(
        DiaryService.isSamePhysicalDir(
          '/storage/emulated/0/JingerNoteData',
          '/storage/emulated/0/Other',
        ),
        isFalse,
      );
    });

    test('任一为 null 视为不同', () {
      expect(DiaryService.isSamePhysicalDir(null, '/a'), isFalse);
      expect(DiaryService.isSamePhysicalDir('/a', null), isFalse);
    });

    test('SAF tree URI 与路径不会误判（需先经 treeUriToPath 解析）', () {
      // 护栏比较的是「已解析的物理路径」，SAF URI 字符串本身不会等于路径，
      // 必须先用原生 treeUriToPath 转换后才能正确匹配——这里验证不会误判为相同。
      expect(
        DiaryService.isSamePhysicalDir(
          'content://com.android.externalstorage.documents/tree/primary:JingerNoteData',
          '/storage/emulated/0/JingerNoteData',
        ),
        isFalse,
      );
    });
  });
}
