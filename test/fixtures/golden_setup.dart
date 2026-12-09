import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Loads the app's variable fonts (Nunito + Inter, declared under `fonts:`
/// in pubspec.yaml) into the test binding so golden renders use the same
/// typefaces as the app instead of the test font. Call once per suite
/// (`setUpAll(loadGoldenFonts)`).
Future<void> loadGoldenFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  final nunito = FontLoader('Nunito')
    ..addFont(rootBundle.load('assets/fonts/Nunito-VariableFont_wght.ttf'));
  final inter = FontLoader('Inter')
    ..addFont(rootBundle.load('assets/fonts/Inter-VariableFont_opsz_wght.ttf'));
  await Future.wait([nunito.load(), inter.load()]);
}

/// Pumps [child] in a fixed-size surface under the light [AppTheme] with a
/// clamped (1.0) text scale, so golden images are stable across machines and
/// locales. The surface is reset on teardown.
Future<void> pumpGolden(
  WidgetTester tester,
  Widget child, {
  Size surfaceSize = const Size(800, 600),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = surfaceSize;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: child!,
      ),
      home: Scaffold(body: Center(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}
