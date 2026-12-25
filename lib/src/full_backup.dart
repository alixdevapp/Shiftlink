// Sauvegarde complète : tous les réglages, cyclistes, séances, parcours et sorties,
// dans un seul fichier. Écrite automatiquement dans Téléchargements/ShiftLink, qui
// reste en place si ShiftLink est désinstallé, et relue après une réinstallation.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class FullBackup {
  static const format = 'ShiftLink-backup';
  static const version = 1;
  static const fileName = 'ShiftLink-sauvegarde.slbak';

  /// Dossiers de l'appli copiés dans la sauvegarde.
  static const folders = ['parcours', 'sorties'];

  /// Limites de sécurité à la lecture : un fichier piégé ne doit pas tout remplir.
  static const maxBytes = 500 * 1024 * 1024;
  static const maxFiles = 20000;

  /// Jamais sauvegardés : connexions à des comptes (à refaire) et état de la sauvegarde elle-même.
  static const excluded = {'garminTokens', 'mywhooshSession', 'backupUri', 'backupHash', 'backupAt'};

  static bool saved(String key) => !excluded.contains(key);

  /// Un nom de fichier sûr : pas de dossier, pas de « .. ».
  static bool safeName(String name) =>
      name.isNotEmpty && name.length <= 200 && !name.contains('/') && !name.contains('\\') && !name.contains('..');

  /// Construit la sauvegarde (JSON compressé) et l'empreinte de son contenu, qui évite
  /// de réécrire un fichier identique. [prefs] : clé → valeur des préférences.
  /// [docs] : dossier des documents de l'appli.
  static (List<int>, String) build(Map<String, Object> prefs, String docs, {String appVersion = ''}) {
    final files = <String, String>{};
    for (final folder in folders) {
      final dir = Directory('$docs/$folder');
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        final name = f.uri.pathSegments.last;
        if (!safeName(name)) continue;
        try {
          files['$folder/$name'] = base64.encode(f.readAsBytesSync());
        } catch (_) {}
      }
    }
    final data = {
      'format': format,
      'version': version,
      'app': appVersion,
      'settings': {
        for (final e in (prefs.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
          if (saved(e.key)) e.key: e.value,
      },
      'files': Map.fromEntries(files.entries.toList()..sort((a, b) => a.key.compareTo(b.key))),
    };
    final json = utf8.encode(jsonEncode(data));
    return (gzip.encode(json), sha256.convert(json).toString());
  }

  /// Ce qu'il y a dans une sauvegarde, pour la confirmation et la restauration.
  static BackupContent parse(List<int> bytes) {
    if (bytes.length > maxBytes) throw const FormatException('Sauvegarde trop volumineuse');
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(gzip.decode(bytes)));
    } catch (_) {
      throw const FormatException('Ce n’est pas une sauvegarde ShiftLink');
    }
    if (data is! Map || data['format'] != format || data['settings'] is! Map) {
      throw const FormatException('Ce n’est pas une sauvegarde ShiftLink');
    }
    if ((data['version'] as num? ?? 0) > version) {
      throw const FormatException('Sauvegarde faite avec une version plus récente de ShiftLink : mets l’appli à jour');
    }
    final settings = <String, Object>{};
    for (final e in (data['settings'] as Map).entries) {
      final k = e.key;
      final v = e.value;
      if (k is! String || !saved(k) || k.length > 300) continue;
      if (v is bool || v is num || v is String) {
        settings[k] = v as Object;
      } else if (v is List && v.every((x) => x is String)) {
        settings[k] = v.cast<String>();
      }
    }
    final files = <String, List<int>>{};
    final raw = data['files'];
    if (raw is Map) {
      if (raw.length > maxFiles) throw const FormatException('Trop de fichiers dans cette sauvegarde');
      for (final e in raw.entries) {
        final k = e.key;
        final v = e.value;
        if (k is! String || v is! String) continue;
        final i = k.indexOf('/');
        if (i < 0 || !folders.contains(k.substring(0, i)) || !safeName(k.substring(i + 1))) continue;
        try {
          files[k] = base64.decode(v);
        } catch (_) {}
      }
    }
    return BackupContent(settings, files, data['app'] is String ? data['app'] as String : '');
  }

  /// Écrit les fichiers de la sauvegarde dans [docs]. Les fichiers déjà présents et
  /// absents de la sauvegarde restent.
  static int writeFiles(BackupContent c, String docs) {
    var n = 0;
    for (final e in c.files.entries) {
      try {
        final f = File('$docs/${e.key}');
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(e.value);
        n++;
      } catch (_) {}
    }
    return n;
  }
}

class BackupContent {
  final Map<String, Object> settings;
  final Map<String, List<int>> files;
  final String appVersion;
  const BackupContent(this.settings, this.files, this.appVersion);

  int get rides => files.keys.where((k) => k.startsWith('sorties/') && k.endsWith('.fit')).length;
  int get routes => files.keys.where((k) => k.startsWith('parcours/')).length;
  int get riders {
    try {
      final r = jsonDecode(settings['riders'] as String? ?? '[]');
      return r is List ? r.length : 0;
    } catch (_) {
      return 0;
    }
  }
}
