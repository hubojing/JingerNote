// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:html' as html;

/// 在 Flutter 首帧渲染后隐藏 index.html 中的 #loader 品牌加载占位。
void hideSplash() {
  // 通过 dynamic 转发，兼容不同 SDK 版本下 dart:html Element API 的细微差异。
  final loader = html.document.getElementById('loader');
  (loader as dynamic)?.classList?.add('hidden');
}
