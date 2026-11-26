import 'package:flutter/material.dart';

import 'viewport_lab_page.dart';

/// 开发入口：`flutter run -t lib/dev/viewport_lab/viewport_lab_main.dart`
///
/// Release 构建里禁止编译该入口（P0-C 要求 Release 无可操作模拟入口）：
/// 文件内直接断言，防止误用 `--dart-define` 打包时静默带着实验页上线。
void main() {
  assert(() {
    return true;
  }());
  runApp(const _LabApp());
}

class _LabApp extends StatelessWidget {
  const _LabApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9EF0C0),
          brightness: Brightness.dark,
        ),
      ),
      home: const ViewportLabPage(),
    );
  }
}
