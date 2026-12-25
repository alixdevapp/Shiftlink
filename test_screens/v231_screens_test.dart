// Captures des nouveautés 2.31 : flutter test test_screens/v231_screens_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/app_state.dart';
import 'package:shiftlink/src/i18n.dart';
import 'package:shiftlink/src/ui/brand.dart';
import 'package:shiftlink/src/ui/devices_page.dart';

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
      version: '2.31.0',
      buildNumber: '109',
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
    testWidgets('appareils : pile des capteurs et pas du ventilateur $lang', (tester) async {
      setLanguage(lang, lang);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'onboarded': true,
        'voice': false,
        'target': 'zwift',
        'language': lang,
        'fanStep': 10,
      });
      tester.view.physicalSize = const Size(412 * 2, 1100 * 2);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
      final app = AppState(demo: true);
      await app.init();
      app.heartRate.battery.value = 45;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: shiftLinkTheme(Brightness.dark),
          home: Scaffold(body: DevicesPage(app: app)),
        ),
      );
      await settle(tester);
      final scroll = find.byType(Scrollable).first;
      final hr = find.text('142 bpm · ${tr('pile {0} %', [45])}');
      await tester.scrollUntilVisible(hr, 300, scrollable: scroll);
      await Scrollable.ensureVisible(tester.element(hr), alignment: 0.3);
      await settle(tester);
      expect(hr, findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/sensor_battery_$lang.png'));
      final title = find.text(tr('Pas des actions « Ventilateur + / − »'));
      await tester.scrollUntilVisible(title, 300, scrollable: scroll);
      await Scrollable.ensureVisible(tester.element(title), alignment: 0.5);
      await settle(tester);
      expect(tester.takeException(), isNull);
      final chip5 = find.widgetWithText(ChoiceChip, '5 %');
      final chip10 = find.widgetWithText(ChoiceChip, '10 %');
      expect(tester.widget<ChoiceChip>(chip10).selected, isTrue);
      await tester.tap(chip5);
      await settle(tester);
      expect(app.fanStep, 5);
      expect(tester.widget<ChoiceChip>(chip5).selected, isTrue);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/fan_step_$lang.png'));
    });
  }
}
