// 2.34 : nouvelle fenêtre de mise à jour (nouveautés, taille, progression, Plus tard / Ignorer).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/app_state.dart';
import 'package:shiftlink/src/i18n.dart';
import 'package:shiftlink/src/net/update_check.dart';
import 'package:shiftlink/src/ui/brand.dart';
import 'package:shiftlink/src/ui/update_dialog.dart';

const _body = '''
{"tag_name":"v2.34.0","html_url":"https://github.com/alixdevapp/Shiftlink/releases/tag/v2.34.0",
 "body":"Intro\\n\\n## What's new\\n\\n- **New update window**: nicer.\\n- Uses [links](https://x.y) too\\n\\n## Install\\n\\n- not this one",
 "assets":[{"name":"ShiftLink-2.34.0.apk","size":78643200,
   "browser_download_url":"https://github.com/alixdevapp/Shiftlink/releases/download/v2.34.0/ShiftLink-2.34.0.apk"}]}
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => setLanguage('fr', 'fr'));

  test('la release donne la taille, la page et les nouveautés sans Markdown', () {
    final u = parseLatestRelease(_body, '2.33.0')!;
    expect(u.version, '2.34.0');
    expect(u.size, 78643200);
    expect(u.page, 'https://github.com/alixdevapp/Shiftlink/releases/tag/v2.34.0');
    expect(u.highlights, ['New update window: nicer.', 'Uses links too']);
    expect(formatSize(u.size), '75 Mo');
    expect(formatSize(0), '');
  });

  test('« Plus tard » : la fenêtre ne revient pas avant 3 jours, ni pendant une sortie', () async {
    SharedPreferences.setMockInitialValues({});
    final app = AppState(demo: true)..prefs = await SharedPreferences.getInstance();
    final u = parseLatestRelease(_body, '2.33.0')!;
    app.update.value = u;
    final t0 = DateTime(2026, 12, 29, 8);
    expect(app.shouldShowUpdateSheet(u, now: t0), isTrue);
    await app.postponeUpdate(now: t0);
    expect(app.shouldShowUpdateSheet(u, now: t0.add(const Duration(days: 2))), isFalse);
    expect(app.shouldShowUpdateSheet(u, now: t0.add(const Duration(days: 3))), isTrue);
    // Une autre version s'affiche tout de suite.
    expect(app.shouldShowUpdateSheet(const UpdateInfo('2.35.0', 'https://github.com/a'), now: t0), isTrue);
    app.ride.recording.value = true;
    expect(app.shouldShowUpdateSheet(u, now: t0.add(const Duration(days: 5))), isFalse);
    app.ride.recording.value = false;
  });

  Future<void> pump(WidgetTester tester, UpdateSheet sheet) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: shiftLinkTheme(Brightness.light),
        home: Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: sheet),
        ),
      ),
    );
  }

  testWidgets('la fenêtre montre version, taille, puis la progression et une erreur', (tester) async {
    final u = parseLatestRelease(_body, '2.33.0')!;
    void Function(double?)? progress;
    late Future<UpdateResult> Function() finish;
    const result = UpdateResult.failed;
    await pump(
      tester,
      UpdateSheet(
        app: null,
        info: u,
        current: '2.33.0',
        install: (u, {onProgress}) {
          progress = onProgress;
          finish = () async => result;
          return Future.delayed(const Duration(seconds: 1), () => finish());
        },
      ),
    );
    expect(find.text('ShiftLink 2.34.0'), findsOneWidget);
    expect(find.text('2.33.0'), findsOneWidget);
    expect(find.text('75 Mo'), findsOneWidget);
    expect(find.text('Nouvelle version'), findsOneWidget);
    // En français, pas de notes anglaises : un texte général à la place.
    expect(find.textContaining('New update window'), findsNothing);
    await tester.tap(find.text('Mettre à jour'));
    await tester.pump();
    progress!(0.5);
    await tester.pump();
    expect(find.text('50 %'), findsOneWidget);
    expect(
      find.text('37.5 Mo / 75 Mo').evaluate().isNotEmpty || find.text('38 Mo / 75 Mo').evaluate().isNotEmpty,
      isTrue,
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.textContaining('Vérifie ta connexion'), findsOneWidget);
  });

  testWidgets('en anglais, les nouveautés de la release s’affichent', (tester) async {
    setLanguage('en', 'en');
    final u = parseLatestRelease(_body, '2.33.0')!;
    await pump(tester, UpdateSheet(app: null, info: u));
    expect(find.text('New update window: nicer.'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);
    expect(find.text('75 MB'), findsOneWidget);
  });
}
