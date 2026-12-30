// Web平台的图片选择实现
import 'dart:html' as html;
import 'dart:async';

Future<String?> pickImageWeb() async {
  final completer = Completer<String?>();
  final input = html.FileUploadInputElement()
    ..accept = 'image/*';
  input.click();
  
  input.onChange.listen((event) {
    final file = input.files?.first;
    if (file != null) {
      final reader = html.FileReader();
      reader.readAsDataUrl(file);
      reader.onLoadEnd.listen((event) {
        final base64Data = reader.result as String;
        completer.complete(base64Data);
      });
    } else {
      completer.complete(null);
    }
  });
  
  return completer.future;
}
