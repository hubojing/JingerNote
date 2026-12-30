// 条件导出：Web 端通过 dart:html 隐藏 HTML 首屏加载占位，
// 非 Web 平台使用空实现，保证移动端不会引入 dart:html。
export 'hide_splash_stub.dart'
    if (dart.library.html) 'hide_splash_web.dart';
