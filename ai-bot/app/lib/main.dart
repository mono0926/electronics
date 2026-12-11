import 'dart:async';

import 'package:ai_bot_app/ui/screens/robot_home_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rive/rive.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await RiveNative.init();
  } on Object catch (_) {
    // テスト環境やネイティブ未対応環境ではフォールバック描画へ切り替える
  }
  unawaited(
    SystemChrome.setPreferredOrientations([
      // クレードル装着向き（画面左=ノッチ, 右=L字Lightning）およびジャイロ軸符号と一致させる
      DeviceOrientation.landscapeRight,
    ]),
  );
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  runApp(const ProviderScope(child: AiBotApp()));
}

class const AiBotApp({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Bot',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4BB6AE)),
        useMaterial3: true,
      ),
      home: const RobotHomeScreen(),
    );
  }
}
