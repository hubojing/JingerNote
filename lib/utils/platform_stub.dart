// 平台占位符文件，用于非Web平台
// 避免在非Web平台上使用dart:html库

// 图片选择函数
Future<String?> pickImageWeb() async {
  throw UnimplementedError('仅在Web平台可用');
}

// 导出函数
Future<void> exportDiaryWeb(String content, String fileName) async {
  throw UnimplementedError('仅在Web平台可用');
}

Future<void> exportAllDiariesWeb(String jsonString) async {
  throw UnimplementedError('仅在Web平台可用');
}

// 导入函数
Future<String?> importSingleDiaryWebImpl() async {
  throw UnimplementedError('仅在Web平台可用');
}

Future<String?> importAllDiariesWebImpl() async {
  throw UnimplementedError('仅在Web平台可用');
}
