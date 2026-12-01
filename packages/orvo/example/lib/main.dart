// Example and integration-test app for orvo.
//
// Phase 0: orvo has no public API yet. This app exists so CI can prove the
// package builds for every target (including `flutter build web --wasm`), and
// it will grow into the dogfood app in Phase 0.x.
import 'package:material_ui/material_ui.dart';
// ignore: unused_import
import 'package:orvo/orvo.dart';

void main() {
  runApp(const OrvoExampleApp());
}

class OrvoExampleApp extends StatelessWidget {
  const OrvoExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'orvo example',
      home: Scaffold(body: Center(child: Text('orvo: Phase 0'))),
    );
  }
}
