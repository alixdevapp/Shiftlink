// 2.31 : pas des actions « Ventilateur + / − » (5, 10 ou 25 %) et pile des capteurs
// (ceinture cardio, cadence, puissance) avec alerte quand elle devient faible.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/actions.dart';
import 'package:shiftlink/src/app_state.dart';
import 'package:shiftlink/src/gestures.dart';
import 'package:shiftlink/src/sensors/headwind.dart';
import 'package:shiftlink/src/sensors/sensor_battery.dart';

void main() {
  Future<AppState> demo(WidgetTester tester, [Map<String, Object> prefs = const {}]) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'onboarded': true, 'language': 'fr', 'voice': false, ...prefs});
    final app = AppState(demo: true);
    await tester.runAsync(app.init);
    return app;
  }

  group('Headwind.nextLevel', () {
    test('pas de 25 % : mêmes paliers qu’avant (0, 25, 50, 75, 100)', () {
      expect(Headwind.nextLevel(0, 1, 25), 25);
      expect(Headwind.nextLevel(50, 1, 25), 75);
      expect(Headwind.nextLevel(75, -1, 25), 50);
      expect(Headwind.nextLevel(25, -1, 25), 0);
    });

    test('pas de 5 et 10 %', () {
      expect(Headwind.nextLevel(75, 1, 5), 80);
      expect(Headwind.nextLevel(75, -1, 5), 70);
      expect(Headwind.nextLevel(70, 1, 10), 80);
      expect(Headwind.nextLevel(70, -1, 10), 60);
    });

    test('réglage entre deux pas : on se cale sur le pas voisin', () {
      // 30 % vient du mode « Suit ta puissance » (crans de 10 %).
      expect(Headwind.nextLevel(30, 1, 25), 50);
      expect(Headwind.nextLevel(30, -1, 25), 25);
      expect(Headwind.nextLevel(35, 1, 10), 40);
      expect(Headwind.nextLevel(35, -1, 10), 30);
    });

    test('butées : jamais sous 0 ni au-dessus de 100', () {
      expect(Headwind.nextLevel(0, -1, 5), 0);
      expect(Headwind.nextLevel(100, 1, 5), 100);
      expect(Headwind.nextLevel(98, 1, 25), 100);
      expect(Headwind.nextLevel(3, -1, 10), 0);
    });

    test('données invalides : pas inconnu = 25 %, réglage hors limites ramené à 0–100', () {
      expect(Headwind.nextLevel(50, 1, 7), 75);
      expect(Headwind.nextLevel(50, 1, 0), 75);
      expect(Headwind.nextLevel(50, 1, -10), 75);
      expect(Headwind.nextLevel(150, -1, 25), 75);
      expect(Headwind.nextLevel(-20, 1, 10), 10);
    });

    test('pas proposés', () => expect(Headwind.buttonSteps, [5, 10, 25]));
  });

  group('Réglage du pas', () {
    testWidgets('25 % par défaut, garde 5 et 10, refuse le reste', (tester) async {
      final app = await demo(tester);
      expect(app.fanStep, 25);
      await tester.runAsync(() => app.setFanStep(10));
      expect(app.fanStep, 10);
      expect(app.prefs?.getInt('fanStep'), 10);
      await tester.runAsync(() => app.setFanStep(7));
      expect(app.fanStep, 10);
      await tester.runAsync(() => app.setFanStep(5));
      expect(app.fanStep, 5);
    });

    testWidgets('valeur enregistrée abîmée : retour à 25 %', (tester) async {
      final app = await demo(tester, {'fanStep': 33});
      expect(app.fanStep, 25);
    });

    testWidgets('Ventilateur + / − suivent le pas choisi', (tester) async {
      final app = await demo(tester, {'fanStep': 10});
      // Le mode démo relie un Headwind à 75 %.
      expect(app.fan.level.value, 75);
      expect(app.perform(ShiftAction.fanDown), isTrue);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(app.fan.level.value, 70);
      expect(app.perform(ShiftAction.fanUp), isTrue);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(app.perform(ShiftAction.fanUp), isTrue);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(app.fan.level.value, 90);
      // Le relâchement ne change rien.
      expect(app.perform(ShiftAction.fanUp, Phase.end), isTrue);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(app.fan.level.value, 90);
    });
  });

  group('SensorBattery.parse (trame Battery Level 0x2A19)', () {
    test('trames réelles', () {
      expect(SensorBattery.parse([0x39]), 57);
      expect(SensorBattery.parse([0x64]), 100);
      expect(SensorBattery.parse([0x00]), 0);
    });

    test('octets en trop ignorés', () => expect(SensorBattery.parse([0x0f, 0x01]), 15));

    test('trame vide ou hors de 0 à 100 : rien', () {
      expect(SensorBattery.parse([]), isNull);
      expect(SensorBattery.parse([0x65]), isNull);
      expect(SensorBattery.parse([0xff]), isNull);
    });

    test('UUID standard', () {
      expect(SensorBattery.service.str, '180f');
      expect(SensorBattery.level.str, '2a19');
    });
  });

  group('Texte de la pile', () {
    test('pile connue ou non', () {
      expect(batteryLabel(45), 'pile 45 %');
      expect(batteryLabel(null), isNull);
    });
  });

  group('Alerte de pile faible des capteurs', () {
    testWidgets('ceinture cardio : alerte à 20 % puis à 10 %, une seule fois chacune', (tester) async {
      final app = await demo(tester);
      final hr = app.heartRate;
      expect(hr.name.value, 'HRM-Pro');
      hr.battery.value = 60;
      expect(app.batteryAlert.value, isNull);
      hr.battery.value = 19;
      expect(app.batteryAlert.value?.name, 'HRM-Pro');
      expect(app.batteryAlert.value?.level, 19);
      expect(app.logs.any((l) => l.contains('Pile faible : HRM-Pro (19 %)')), isTrue);
      app.batteryAlert.value = null;
      hr.battery.value = 17;
      expect(app.batteryAlert.value, isNull);
      hr.battery.value = 9;
      expect(app.batteryAlert.value?.level, 9);
      // Rechargée puis faible à nouveau : on prévient encore.
      app.batteryAlert.value = null;
      hr.battery.value = 90;
      hr.battery.value = 15;
      expect(app.batteryAlert.value?.level, 15);
    });

    testWidgets('capteurs de puissance et de cadence', (tester) async {
      final app = await demo(tester);
      app.powerSensor.name.value = 'Assioma';
      app.powerSensor.battery.value = 12;
      expect(app.batteryAlert.value?.name, 'Assioma');
      app.cadenceSensor.name.value = 'Wahoo RPM';
      app.cadenceSensor.battery.value = 5;
      expect(app.batteryAlert.value?.name, 'Wahoo RPM');
      expect(app.batteryAlert.value?.level, 5);
    });

    testWidgets('capteur sans nom ou pile inconnue : pas d’alerte', (tester) async {
      final app = await demo(tester);
      app.cadenceSensor.battery.value = 5;
      expect(app.batteryAlert.value, isNull);
      app.heartRate.battery.value = null;
      expect(app.batteryAlert.value, isNull);
    });

    testWidgets('capteur oublié : la pile est effacée', (tester) async {
      final app = await demo(tester);
      app.heartRate.battery.value = 40;
      await tester.runAsync(app.heartRate.disconnect);
      expect(app.heartRate.battery.value, isNull);
      app.powerSensor.battery.value = 40;
      await tester.runAsync(app.powerSensor.disconnect);
      expect(app.powerSensor.battery.value, isNull);
    });
  });
}
