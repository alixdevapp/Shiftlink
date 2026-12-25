// Pile des capteurs (ceinture cardio, capteur de cadence, capteur de puissance).
//
// Code écrit pour ShiftLink. Service Bluetooth standard « Battery » (0x180F),
// caractéristique « Battery Level » (0x2A19) : un octet, de 0 à 100 %.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../i18n.dart';

/// Texte « pile 45 % » à afficher sous un capteur, ou null si sa pile est inconnue.
String? batteryLabel(int? level) => level == null ? null : tr('pile {0} %', [level]);

class SensorBattery {
  static final service = Guid('180f');
  static final level = Guid('2a19');

  /// Niveau lu dans une trame « Battery Level », ou null si elle est vide ou hors de 0 à 100.
  static int? parse(List<int> value) {
    if (value.isEmpty) return null;
    final v = value[0];
    return v >= 0 && v <= 100 ? v : null;
  }

  /// Lit la pile de [device] puis suit ses changements dans [into].
  /// Facultatif : un capteur sans pile lisible ne gêne rien, les erreurs sont ignorées.
  static Future<void> follow(BluetoothDevice device, List<BluetoothService> services, ValueNotifier<int?> into) async {
    final c = services
        .where((s) => s.uuid == service)
        .expand((s) => s.characteristics)
        .where((c) => c.uuid == level)
        .firstOrNull;
    if (c == null) return;
    try {
      into.value = parse(await c.read()) ?? into.value;
      if (c.properties.notify) {
        final sub = c.onValueReceived.listen((v) => into.value = parse(v) ?? into.value);
        device.cancelWhenDisconnected(sub);
        await c.setNotifyValue(true);
      }
    } catch (_) {}
  }
}
