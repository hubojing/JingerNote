import 'package:flutter/material.dart';
import 'package:jingernote/pages/home_page.dart';

void main() {
  runApp(const JingerNoteApp());
}

class JingerNoteApp extends StatelessWidget {
  const JingerNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'JingerNote',
      theme: ThemeData(
        primarySwatch: Colors.blue,
      ),
      home: const HomePage(),
      debugShowCheckedModeBanner: false,
    );
  }
}
