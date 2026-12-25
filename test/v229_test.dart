// 2.29 : sauvegarde complète automatique, gardée hors de l'appli, et restauration.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiftlink/src/full_backup.dart';
import 'package:shiftlink/src/i18n.dart';

void main() {
  late Directory docs;
  setUp(() {
    docs = Directory.systemTemp.createTempSync('sl_docs');
    Directory('${docs.path}/parcours').createSync();
    Directory('${docs.path}/sorties').createSync();
    File('${docs.path}/parcours/abc.json').writeAsStringSync('{"name":"Col"}');
    File('${docs.path}/sorties/ShiftLink-2026-12-01-18h00.fit').writeAsBytesSync([0, 1, 2, 255]);
    File('${docs.path}/sorties/ShiftLink-2026-12-01-18h00.json').writeAsStringSync('{}');
    Directory('${docs.path}/garmin').createSync();
    File('${docs.path}/garmin/x.fit').writeAsBytesSync([9]);
  });
  tearDown(() => docs.deleteSync(recursive: true));

  final prefs = <String, Object>{
    'riders': jsonEncode([
      {'name': 'Alex', 'ftp': 250},
      {'name': 'Léa', 'ftp': 200},
    ]),
    'workouts': '[{"name":"Sweet spot"}]',
    'activePlanId': 'base',
    'ftp': 250,
    'weight': 72.5,
    'autoShift': true,
    'hudFields': ['power', 'cadence'],
    'onboarded': true,
    'trainerId': 'AA:BB',
    'garminTokens': 'secret',
    'mywhooshSession': 'secret',
    'backupUri': 'content://x',
    'backupHash': 'h',
  };

  test('tout est sauvegardé puis relu : réglages, cyclistes, parcours, sorties', () {
    final (bytes, hash) = FullBackup.build(prefs, docs.path, appVersion: '2.29.0');
    expect(hash, hasLength(64));
    final c = FullBackup.parse(bytes);
    expect(c.appVersion, '2.29.0');
    expect(c.settings['riders'], prefs['riders']);
    expect(c.settings['workouts'], prefs['workouts']);
    expect(c.settings['ftp'], 250);
    expect(c.settings['weight'], 72.5);
    expect(c.settings['autoShift'], true);
    expect(c.settings['hudFields'], ['power', 'cadence']);
    expect(c.settings['onboarded'], true);
    expect(c.settings['trainerId'], 'AA:BB');
    expect(c.riders, 2);
    expect(c.routes, 1);
    expect(c.rides, 1);
    expect(c.files['sorties/ShiftLink-2026-12-01-18h00.fit'], [0, 1, 2, 255]);
    // Le dossier garmin (fichiers temporaires d'envoi) n'y est pas.
    expect(c.files.keys.any((k) => k.startsWith('garmin')), isFalse);
  });

  test('les connexions aux comptes et l’état de la sauvegarde ne sont pas copiés', () {
    final (bytes, _) = FullBackup.build(prefs, docs.path);
    final c = FullBackup.parse(bytes);
    for (final k in ['garminTokens', 'mywhooshSession', 'backupUri', 'backupHash']) {
      expect(c.settings.containsKey(k), isFalse, reason: k);
    }
  });

  test('même contenu, même empreinte : pas de réécriture inutile', () {
    final (_, h1) = FullBackup.build(prefs, docs.path);
    final (_, h2) = FullBackup.build({...prefs, 'backupHash': 'autre'}, docs.path);
    expect(h1, h2);
    final (_, h3) = FullBackup.build({...prefs, 'ftp': 251}, docs.path);
    expect(h3, isNot(h1));
  });

  test('restauration sur un téléphone vide : les fichiers reviennent à leur place', () {
    final (bytes, _) = FullBackup.build(prefs, docs.path);
    final fresh = Directory.systemTemp.createTempSync('sl_fresh');
    try {
      final n = FullBackup.writeFiles(FullBackup.parse(bytes), fresh.path);
      expect(n, 3);
      expect(File('${fresh.path}/parcours/abc.json').readAsStringSync(), '{"name":"Col"}');
      expect(File('${fresh.path}/sorties/ShiftLink-2026-12-01-18h00.fit').readAsBytesSync(), [0, 1, 2, 255]);
    } finally {
      fresh.deleteSync(recursive: true);
    }
  });

  test('un fichier piégé ne peut pas écrire hors des dossiers de l’appli', () {
    final evil = gzip.encode(
      utf8.encode(
        jsonEncode({
          'format': FullBackup.format,
          'version': 1,
          'settings': {'garminTokens': 'pirate', 'ftp': 300},
          'files': {
            '../shared_prefs/x.xml': base64.encode([1]),
            'sorties/../../x': base64.encode([1]),
            'autre/a.json': base64.encode([1]),
            'parcours/ok.json': base64.encode([1]),
          },
        }),
      ),
    );
    final c = FullBackup.parse(evil);
    expect(c.files.keys, ['parcours/ok.json']);
    expect(c.settings, {'ftp': 300});
  });

  test('un autre fichier est refusé avec un message clair', () {
    expect(() => FullBackup.parse(utf8.encode('{"format":"ShiftLink"}')), throwsFormatException);
    final newer = gzip.encode(utf8.encode(jsonEncode({'format': FullBackup.format, 'version': 99, 'settings': {}})));
    expect(() => FullBackup.parse(newer), throwsA(isA<FormatException>()));
  });

  test('libellés traduits', () {
    setLanguage('en', 'fr');
    expect(tr('Restaurer ma sauvegarde'), 'Restore my backup');
    expect(tr('Sauvegarde automatique'), 'Automatic backup');
    setLanguage('fr', 'fr');
  });
}
