import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habitscape/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Golden comparator tolerant to cross-platform rasterization differences
/// (antialiasing/hinting diverge by up to ~0.6% of pixels between the
/// Windows dev machines that generate the PNGs and the Linux CI runners).
/// The pattern follows the flutter_test documentation example.
class TolerancedGoldenFileComparator extends LocalFileComparator {
  TolerancedGoldenFileComparator(
    super.testFile, {
    required double precisionTolerance,
  }) : assert(
         0 <= precisionTolerance && precisionTolerance <= 1,
         'precisionTolerance must be between 0 and 1',
       ),
       _precisionTolerance = precisionTolerance;

  final double _precisionTolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final ComparisonResult result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );

    final bool passed =
        result.passed || result.diffPercent <= _precisionTolerance;
    if (passed) {
      result.dispose();
      return true;
    }

    final String error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

/// Installs the toleranced comparator for the golden suite in [testFile]
/// (its directory becomes the golden-file base, like the default
/// per-suite comparator). Call from `setUpAll` before any golden test.
void installTolerantGoldenComparator(Uri testFile) {
  goldenFileComparator = TolerancedGoldenFileComparator(
    testFile,
    precisionTolerance: 0.01,
  );
}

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
