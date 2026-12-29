// Unités d'affichage : kilomètres (par défaut) ou miles.
// Les calculs restent en mètres et km/h ; seul l'affichage change.
import 'package:flutter/foundation.dart';

/// true : vitesses en mph et distances en miles.
final ValueNotifier<bool> useMiles = ValueNotifier(false);

const metersPerMile = 1609.344;

/// Vitesse affichée (km/h ou mph) à partir de km/h.
double speedValue(num kmh) => useMiles.value ? kmh * 1000 / metersPerMile : kmh.toDouble();

/// Distance affichée (km ou mi) à partir de mètres.
double distanceValue(num meters) => meters / (useMiles.value ? metersPerMile : 1000);

String get speedUnit => useMiles.value ? 'mph' : 'km/h';
String get distanceUnit => useMiles.value ? 'mi' : 'km';

String _dec(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

/// « 32,4 » (sans unité), dans l'unité choisie.
String speedNumber(num kmh) => _dec(speedValue(kmh));

/// « 12,3 » (sans unité), dans l'unité choisie.
String distanceNumber(num meters) => _dec(distanceValue(meters));

/// « 32,4 km/h » ou « 20,1 mph ».
String speedText(num kmh) => '${speedNumber(kmh)} $speedUnit';

/// « 12,3 km » ou « 7,6 mi ».
String distanceText(num meters) => '${distanceNumber(meters)} $distanceUnit';
