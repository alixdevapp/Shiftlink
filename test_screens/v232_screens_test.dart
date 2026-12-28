// Captures des nouveautés 2.32 : flutter test test_screens/v232_screens_test.dart --update-goldens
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
import 'package:shiftlink/src/ui/brand.dart';
import 'package:shiftlink/src/ui/buttons_page.dart';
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
      version: '2.32.0',
      buildNumber: '112',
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
    void phone(WidgetTester tester) {
      tester.view.physicalSize = const Size(412 * 2, 1100 * 2);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);
    }

    Future<AppState> start(String lang) async {
      setLanguage(lang, lang);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({'onboarded': true, 'voice': false, 'target': 'panoroad', 'language': lang});
      final app = AppState(demo: true);
      await app.init();
      return app;
    }

    testWidgets('liste des applis : Panoroad $lang', (tester) async {
      phone(tester);
      final app = await start(lang);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: shiftLinkTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(onPressed: () => pickTarget(context, app), child: const Text('open')),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      final row = find.text(tr('Vraies routes en liberté (ordinateur, iPhone, Android), connexion OpenBikeControl en Wi-Fi'));
      await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).last);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(row, findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/panoroad_$lang.png'));
    });

    testWidgets('boutons : action Freiner $lang', (tester) async {
      phone(tester);
      final app = await start(lang);
      final driver = ZwiftRideDriver(ZwiftIds.rideService);
      final c = ConnectedController(BluetoothDevice.fromId('AA:BB:CC:DD:EE:02'), driver, 'Zwift Ride');
      await app.keymap.set(driver, 'navLeft', Gesture.click, ShiftAction.brake);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: shiftLinkTheme(Brightness.dark),
          home: ButtonsPage(app: app, controller: c),
        ),
      );
      await settle(tester);
      final assigned = find.text(tr('Freiner'));
      expect(assigned, findsOneWidget);
      await tester.ensureVisible(assigned);
      await settle(tester);
      await tester.tap(assigned);
      await settle(tester);
      expect(tester.takeException(), isNull);
      final inSheet = find.descendant(of: find.byType(ListTile), matching: find.text(tr('Freiner')));
      expect(inSheet, findsOneWidget);
      await tester.ensureVisible(inSheet);
      await settle(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/brake_action_$lang.png'));
    });
  }
}
