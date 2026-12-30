// Web平台的导出实现
import 'dart:html' as html;
import 'dart:convert';
import 'dart:async';

Future<void> exportDiaryWeb(String content, String fileName) async {
  final bytes = utf8.encode(content);
  final blob = html.Blob([bytes], 'text/markdown');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..setAttribute('download', fileName)
    ..click();
  html.Url.revokeObjectUrl(url);
}

Future<void> exportAllDiariesWeb(String jsonString) async {
  final bytes = utf8.encode(jsonString);
  final blob = html.Blob([bytes], 'application/json');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..setAttribute('download', 'jingernote_backup.json')
    ..click();
  html.Url.revokeObjectUrl(url);
}

// Web平台的导入实现
Future<String?> importSingleDiaryWebImpl() async {
  final completer = Completer<String?>();
  final input = html.FileUploadInputElement()
    ..accept = '.md,text/markdown';
  input.click();
  
  input.onChange.listen((event) {
    final file = input.files?.first;
    if (file != null) {
      final reader = html.FileReader();
      reader.readAsText(file);
      reader.onLoadEnd.listen((event) {
        final content = reader.result as String;
        completer.complete(content);
      });
    } else {
      completer.complete(null);
    }
  });
  
  return completer.future;
}

Future<String?> importAllDiariesWebImpl() async {
  final completer = Completer<String?>();
  final input = html.FileUploadInputElement()
    ..accept = '.json,application/json';
  input.click();
  
  input.onChange.listen((event) {
    final file = input.files?.first;
    if (file != null) {
      final reader = html.FileReader();
      reader.readAsText(file);
      reader.onLoadEnd.listen((event) {
        final content = reader.result as String;
        completer.complete(content);
      });
    } else {
      completer.complete(null);
    }
  });
  
  return completer.future;
}
