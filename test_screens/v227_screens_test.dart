// Captures des nouveautés 2.27 : flutter test test_screens/v227_screens_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/app_state.dart';
import 'package:shiftlink/src/i18n.dart';
import 'package:shiftlink/src/trainer/gears.dart';
import 'package:shiftlink/src/ui/brand.dart';
import 'package:shiftlink/src/ui/shifting_page.dart';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/sdk/flutter'}/bin/cache/artifacts/material_fonts';
  setUpAll(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    PackageInfo.setMockInitialValues(
      appName: 'ShiftLink',
      packageName: 'app.shiftlink',
      version: '2.27.0',
      buildNumber: '105',
      buildSignature: '',
    );
    await loadFont('Barlow', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/Barlow-$w.ttf',
    ]);
    await loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
  });
  tearDown(() => setLanguage('fr', 'fr'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final (lang, scale) in [('fr', 1.0), ('de', 1.6)]) {
    testWidgets('cibles ERG dans les réglages avancés $lang', (tester) async {
      setLanguage(lang, lang);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'onboarded': true,
        'voice': false,
        'target': 'zwift',
        'language': lang,
        'shifting': const ShiftingConfig(ergPreset2: 1000).encode(),
      });
      tester.view.physicalSize = const Size(412 * 2, 1100 * 2);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
      final app = AppState(demo: true);
      await app.init();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: shiftLinkTheme(Brightness.dark),
          home: ShiftingPage(app: app),
        ),
      );
      await settle(tester);
      final scroll = find.byType(Scrollable).first;
      final advanced = find.text(tr('Réglages avancés'));
      await tester.scrollUntilVisible(advanced, 300, scrollable: scroll);
      await tester.tap(advanced);
      await settle(tester);
      final title = find.text(tr('Cibles ERG'));
      await tester.scrollUntilVisible(title, 300, scrollable: scroll);
      await Scrollable.ensureVisible(tester.element(title), alignment: 0.2);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(tr('Cible 1 (W)')), findsOneWidget);
      expect(find.text('1000'), findsOneWidget);
      // + sur la cible 1 : 310 W.
      final row1 = find.ancestor(of: find.text(tr('Cible 1 (W)')), matching: find.byType(Row)).first;
      await tester.tap(find.descendant(of: row1, matching: find.byIcon(Icons.add)));
      await settle(tester);
      expect(find.text('310'), findsOneWidget);
      expect(app.shifting.ergPreset1, 310);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/erg_targets_$lang.png'));
    });
  }
}
