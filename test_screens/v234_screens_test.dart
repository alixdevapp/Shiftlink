// Captures de la fenêtre de mise à jour 2.34 : flutter test test_screens/v234_screens_test.dart --update-goldens
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiftlink/src/i18n.dart';
import 'package:shiftlink/src/net/update_check.dart';
import 'package:shiftlink/src/ui/brand.dart';
import 'package:shiftlink/src/ui/update_dialog.dart';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

const _u = UpdateInfo(
  '2.34.0',
  'https://github.com/alixdevapp/Shiftlink/releases/download/v2.34.0/ShiftLink-2.34.0.apk',
  size: 78643200,
  page: 'https://github.com/alixdevapp/Shiftlink/releases/tag/v2.34.0',
  highlights: [
    'New update window: what’s new, download size and a progress ring.',
    'No interruptions during a ride: just a short message.',
  ],
);

void main() {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/flutter'}/bin/cache/artifacts/material_fonts';
  setUpAll(() async {
    await loadFont('Barlow', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) 'assets/fonts/Barlow-$w.ttf',
    ]);
    await loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
  });
  tearDown(() => setLanguage('fr', 'fr'));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(412 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final (lang, dark) in [('fr', false), ('fr', true), ('en', true)]) {
    final name = '${lang}_${dark ? 'dark' : 'light'}';
    testWidgets('fenêtre de mise à jour $name', (tester) async {
      phone(tester);
      setLanguage(lang, lang);
      void Function(double?)? progress;
      final done = Completer<UpdateResult>();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: shiftLinkTheme(dark ? Brightness.dark : Brightness.light),
          home: Scaffold(
            appBar: AppBar(title: const BrandHeader(size: 32)),
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => UpdateSheet(
                      app: null,
                      info: _u,
                      current: '2.33.0',
                      install: (u, {onProgress}) {
                        progress = onProgress;
                        return done.future;
                      },
                    ),
                  ),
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
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v234_update_$name.png'));
      await tester.tap(find.text(tr('Mettre à jour')));
      await tester.pump();
      progress!(0.62);
      await settle(tester);
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v234_update_progress_$name.png'));
      done.complete(UpdateResult.failed);
      await settle(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/v234_update_failed_$name.png'));
    });
  }
}
