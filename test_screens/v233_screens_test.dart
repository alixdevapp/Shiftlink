// Captures des nouveautés 2.33 : flutter test test_screens/v233_screens_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' show BluetoothDevice;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/actions.dart';
import 'package:shiftlink/src/app_state.dart';
import 'package:shiftlink/src/controller_manager.dart';
import 'package:shiftlink/src/controllers/zwift_drivers.dart';
import 'package:shiftlink/src/i18n.dart';
import 'package:shiftlink/src/trainer/gears.dart';
import 'package:shiftlink/src/ui/brand.dart';
import 'package:shiftlink/src/ui/buttons_page.dart';
import 'package:shiftlink/src/ui/devices_page.dart';
import 'package:shiftlink/src/ui/settings_page.dart';
import 'package:shiftlink/src/ui/shifting_page.dart';
import 'package:shiftlink/src/ui/workout_editor.dart';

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
      version: '2.33.0',
      buildNumber: '113',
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

  for (final lang in ['fr', 'de']) {
    void phone(WidgetTester tester) {
      tester.view.physicalSize = const Size(412 * 2, 1100 * 2);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
    }

    Future<AppState> start(String lang, [String target = 'zwift']) async {
      setLanguage(lang, lang);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({'onboarded': true, 'voice': false, 'target': target, 'language': lang});
      final app = AppState(demo: true);
      await app.init();
      return app;
    }

    Widget wrap(Widget home) =>
        MaterialApp(debugShowCheckedModeBanner: false, theme: shiftLinkTheme(Brightness.dark), home: home);

    testWidgets('boutons : vitesses par appui $lang', (tester) async {
      phone(tester);
      final app = await start(lang);
      final driver = ZwiftClickDriver();
      final c = ConnectedController(BluetoothDevice.fromId('AA:BB:CC:DD:EE:01'), driver, 'Zwift Click');
      await app.keymap.setCount(driver, 'plus', Gesture.click, 2);
      await tester.pumpWidget(wrap(ButtonsPage(app: app, controller: c)));
      await settle(tester);
      final assigned = find.textContaining('×2');
      expect(assigned, findsOneWidget);
      await tester.tap(assigned);
      await settle(tester);
      expect(tester.takeException(), isNull);
      final chips = find.text(tr('Vitesses par appui'));
      expect(chips, findsWidgets);
      await tester.ensureVisible(chips.first);
      await settle(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v233_shift_count_$lang.png'));
    });

    testWidgets('manette : renommer $lang', (tester) async {
      phone(tester);
      final app = await start(lang);
      final c = ConnectedController(BluetoothDevice.fromId('AA:BB:CC:DD:EE:01'), ZwiftClickDriver(), 'Zwift Click');
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => renameControllerDialog(context, app, c),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(tr('Nom de la manette')), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v233_rename_$lang.png'));
    });

    testWidgets('vitesses : roue, triple, ERG %, zone $lang', (tester) async {
      phone(tester);
      final app = await start(lang);
      final road = ShiftingConfig.fromPreset(gearPresets.firstWhere((p) => p.id == 'road12'));
      await app.setShifting(road.copyWith(doubleRing: true, midRing: 42, ergInPercent: true, zone: true));
      await tester.pumpWidget(wrap(ShiftingPage(app: app)));
      await settle(tester);
      final scroll = find.byType(Scrollable).first;
      final triple = find.text(tr('Plateau du milieu (0 = aucun)'));
      await tester.scrollUntilVisible(triple, 200, scrollable: scroll);
      await settle(tester);
      expect(triple, findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v233_triple_$lang.png'));
      final advanced = find.text(tr('Réglages avancés'));
      await tester.scrollUntilVisible(advanced, 200, scrollable: scroll);
      await tester.tap(advanced);
      await settle(tester);
      for (final (key, name) in [
        ('Roue (circonférence, mm)', 'wheel'),
        ('Cible 1 (% FTP)', 'erg_pct'),
        ('Rouler dans une zone', 'zone'),
      ]) {
        final f = find.textContaining(tr(key));
        await tester.scrollUntilVisible(f.first, 200, scrollable: scroll);
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(f, findsWidgets);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v233_${name}_$lang.png'));
      }
    });

    testWidgets('terrain libre $lang', (tester) async {
      phone(tester);
      final app = await start(lang);
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: ListView(padding: const EdgeInsets.all(16), children: [TerrainCard(app: app)]),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.byTooltip(tr('Plus')).first);
      await tester.tap(find.byTooltip(tr('Plus')).last);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(tr('Terrain libre')), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v233_terrain_$lang.png'));
    });

    testWidgets('réglages : miles $lang', (tester) async {
      phone(tester);
      final app = await start(lang);
      await tester.pumpWidget(wrap(SettingsPage(app: app)));
      await settle(tester);
      final f = find.text(tr('Miles'));
      await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
      await settle(tester);
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v233_miles_$lang.png'));
    });
  }
}
