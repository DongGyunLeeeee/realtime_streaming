import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:media_kit/media_kit.dart'; // 추가

import 'stream_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized(); // 필수!

  // 화면 꺼지지 않게(항상 켜져있는 앱 요구사항)
  await WakelockPlus.enable();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Realtime Streaming',
      theme: ThemeData(useMaterial3: true),
      home: const StreamPage(),
    );
  }
}
