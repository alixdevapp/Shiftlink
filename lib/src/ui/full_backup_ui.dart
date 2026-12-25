// Sauvegarde complète : restaurer depuis un fichier, partager la sauvegarde.
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_state.dart';
import '../full_backup.dart';
import '../i18n.dart';

/// Choisit une sauvegarde (Téléchargements/ShiftLink par défaut), demande confirmation, puis restaure.
Future<bool> restoreFullBackup(BuildContext context, AppState app) async {
  final messenger = ScaffoldMessenger.of(context);
  void toast(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  final picked = await FilePicker.pickFiles();
  if (picked.isEmpty) return false;
  final BackupContent c;
  try {
    final file = picked.first.xFile;
    if (await file.length() > FullBackup.maxBytes) throw const FormatException('Sauvegarde trop volumineuse');
    c = FullBackup.parse(await file.readAsBytes());
  } on FormatException catch (e) {
    toast(tr(e.message));
    return false;
  } catch (_) {
    toast(tr('Ce n’est pas une sauvegarde ShiftLink'));
    return false;
  }
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c2) => AlertDialog(
      title: Text(tr('Restaurer cette sauvegarde ?')),
      content: Text(
        tr('{0} réglages, {1} cyclistes, {2} parcours et {3} sorties. Ils remplacent ceux de ce téléphone.', [
          c.settings.length,
          c.riders,
          c.routes,
          c.rides,
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c2, false), child: Text(tr('Annuler'))),
        FilledButton(onPressed: () => Navigator.pop(c2, true), child: Text(tr('Restaurer'))),
      ],
    ),
  );
  if (ok != true) return false;
  await app.restoreBackup(c);
  toast(tr('Sauvegarde restaurée.'));
  return true;
}

/// Partage la sauvegarde complète (Drive, e-mail…), pour la garder hors du téléphone.
Future<void> shareFullBackup(AppState app) async {
  final (bytes, _) = await app.buildBackup();
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/share-${FullBackup.fileName}');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/octet-stream')],
      subject: tr('Sauvegarde ShiftLink'),
    ),
  );
}

/// « il y a 5 min », « aujourd'hui à 18:02 », « le 3/12 à 09:15 ».
String backupWhen(DateTime? t) {
  if (t == null) return tr('Pas encore faite');
  final now = DateTime.now();
  final d = now.difference(t);
  String two(int v) => v.toString().padLeft(2, '0');
  if (d.inMinutes < 1) return tr('À l’instant');
  if (d.inMinutes < 60) return tr('Il y a {0} min', [d.inMinutes]);
  final hm = '${two(t.hour)}:${two(t.minute)}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) return tr('Aujourd’hui à {0}', [hm]);
  return tr('Le {0} à {1}', ['${t.day}/${t.month}', hm]);
}
