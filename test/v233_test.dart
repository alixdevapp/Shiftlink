// 2.33 : tout ce qui restait de côté. Vitesses par appui, nom des manettes, roue,
// triple plateau, ERG en % de la FTP, mode Zone, trainer muet, terrain libre, miles,
// Tacx Alpine, Wattbike Atom et « regarder sur le côté » (0x1C).
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/actions.dart';
import 'package:shiftlink/src/app_state.dart';
import 'package:shiftlink/src/controller_manager.dart';
import 'package:shiftlink/src/controllers/driver.dart';
import 'package:shiftlink/src/controllers/simple_drivers.dart';
import 'package:shiftlink/src/controllers/steering_drivers.dart';
import 'package:shiftlink/src/controllers/zwift_drivers.dart';
import 'package:shiftlink/src/i18n.dart';
import 'package:shiftlink/src/keymap.dart';
import 'package:shiftlink/src/outputs/obc_server.dart';
import 'package:shiftlink/src/sensors/incline.dart';
import 'package:shiftlink/src/trainer/ftms.dart';
import 'package:shiftlink/src/trainer/gears.dart';
import 'package:shiftlink/src/trainer/proxy.dart';
import 'package:shiftlink/src/trainer/route.dart';
import 'package:shiftlink/src/trainer/stall_watch.dart';
import 'package:shiftlink/src/trainer/trainer_client.dart';
import 'package:shiftlink/src/units.dart';

Uint8List _b(List<int> v) => Uint8List.fromList(v);
final _any = Guid('0000fea1-0000-1000-8000-00805f9b34fb');

/// Trame Indoor Bike Data avec cadence et puissance.
Uint8List bikeData(double rpm, int watts) {
  final b = ByteData(8);
  b.setUint16(0, 0x44, Endian.little);
  b.setUint16(2, 3000, Endian.little);
  b.setUint16(4, (rpm * 2).round(), Endian.little);
  b.setInt16(6, watts, Endian.little);
  return b.buffer.asUint8List();
}

int? powerOf(Uint8List cmd) =>
    cmd[0] == Ftms.opSetTargetPower ? ByteData.sublistView(cmd).getInt16(1, Endian.little) : null;

List<int> varint(int v) {
  final out = <int>[];
  while (v >= 0x80) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return out;
}

int zigzag(int v) => v >= 0 ? v * 2 : -v * 2 - 1;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    setLanguage('fr', 'fr');
    useMiles.value = false;
  });

  Future<AppState> demo(WidgetTester tester, String target, [Map<String, Object> more = const {}]) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'onboarded': true,
      'language': 'fr',
      'voice': false,
      'target': target,
      ...more,
    });
    final app = AppState(demo: true);
    await tester.runAsync(app.init);
    return app;
  }

  group('Vitesses par appui', () {
    test('1 par défaut, 2 à 4 réglables, seulement pour Plus dur / Plus facile', () async {
      SharedPreferences.setMockInitialValues({});
      final k = Keymap(await SharedPreferences.getInstance(), 'test');
      final d = ZwiftClickDriver();
      final b = d.buttons.first.id;
      expect(k.countFor(d, b, Gesture.click), 1);
      await k.set(d, b, Gesture.click, ShiftAction.shiftUp);
      await k.setCount(d, b, Gesture.click, 3);
      expect(k.countFor(d, b, Gesture.click), 3);
      // Une autre action : le nombre ne compte plus.
      await k.set(d, b, Gesture.click, ShiftAction.select);
      expect(k.countFor(d, b, Gesture.click), 1);
    });

    test('bornes : jamais moins de 1 ni plus de 4, 1 efface le réglage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final k = Keymap(prefs, 'test');
      final d = ZwiftClickDriver();
      final b = d.buttons.first.id;
      await k.set(d, b, Gesture.double, ShiftAction.shiftDown);
      await k.setCount(d, b, Gesture.double, 9);
      expect(k.countFor(d, b, Gesture.double), Keymap.maxShiftCount);
      await k.setCount(d, b, Gesture.double, 1);
      expect(k.countFor(d, b, Gesture.double), 1);
      expect(prefs.getString('keymap.test'), isNot(contains('#n')));
    });

    test('réglage abîmé : 1 vitesse', () async {
      SharedPreferences.setMockInitialValues({
        'keymap.test': '{"zwiftClick/plus":{"click":"shiftUp","click#n":"abc"}}',
      });
      final k = Keymap(await SharedPreferences.getInstance(), 'test');
      expect(k.countFor(ZwiftClickDriver(), 'plus', Gesture.click), 1);
    });

    testWidgets('shiftMany : les vitesses partent une par une, 150 ms d’écart', (tester) async {
      final app = await demo(tester, 'zwift');
      final before = app.shifts;
      app.shiftMany(1, 3);
      expect(app.shifts, before + 1);
      await tester.pump(AppState.multiShiftGap);
      expect(app.shifts, before + 2);
      await tester.pump(AppState.multiShiftGap);
      expect(app.shifts, before + 3);
      await tester.pump(const Duration(seconds: 1));
      expect(app.shifts, before + 3);
      // Nombre invalide : ramené à 1..4.
      app.shiftMany(-1, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(app.shifts, before + 4);
    });
  });

  group('Nom des manettes', () {
    ConnectedController make() =>
        ConnectedController(BluetoothDevice.fromId('AA:BB:CC:DD:EE:01'), ZwiftClickDriver(), 'Zwift Click');

    testWidgets('un nom : réglages à part, recopiés de ceux du modèle', (tester) async {
      final app = await demo(tester, 'zwift');
      final c = make();
      await tester.runAsync(() => app.keymap.set(c.driver, 'plus', Gesture.click, ShiftAction.shiftDown));
      await tester.runAsync(() => app.renameController(c, '  Manette   gauche '));
      expect(c.name, 'Manette gauche');
      expect(c.driver.scope, 'AA:BB:CC:DD:EE:01');
      expect(c.driver.keymapId, 'zwiftClick@AA:BB:CC:DD:EE:01');
      // Recopié : même action, puis réglage à part.
      expect(app.keymap.actionFor(c.driver, 'plus', Gesture.click), ShiftAction.shiftDown);
      await tester.runAsync(() => app.keymap.set(c.driver, 'plus', Gesture.click, ShiftAction.select));
      final other = ZwiftClickDriver();
      expect(app.keymap.actionFor(other, 'plus', Gesture.click), ShiftAction.shiftDown);
      expect(app.prefs!.getString('ctrlName.AA:BB:CC:DD:EE:01'), 'Manette gauche');
    });

    testWidgets('nom vide ou celui d’origine : on revient au modèle', (tester) async {
      final app = await demo(tester, 'zwift');
      final c = make();
      await tester.runAsync(() => app.renameController(c, 'Droite'));
      await tester.runAsync(() => app.renameController(c, '   '));
      expect(c.name, 'Zwift Click');
      expect(c.driver.scope, isNull);
      expect(app.prefs!.getString('ctrlName.AA:BB:CC:DD:EE:01'), isNull);
      await tester.runAsync(() => app.renameController(c, 'Zwift Click'));
      expect(c.driver.scope, isNull);
    });

    testWidgets('nom trop long : coupé à 30 caractères', (tester) async {
      final app = await demo(tester, 'zwift');
      final c = make();
      await tester.runAsync(() => app.renameController(c, 'x' * 50));
      expect(c.name.length, AppState.maxControllerName);
    });

    testWidgets('pas de nom pour la direction du téléphone', (tester) async {
      final app = await demo(tester, 'zwift');
      final c = ConnectedController(BluetoothDevice.fromId('AA:BB:CC:DD:EE:02'), PhoneSteeringDriver(), 'Téléphone');
      await tester.runAsync(() => app.renameController(c, 'Guidon'));
      expect(c.name, 'Téléphone');
      expect(c.driver.scope, isNull);
    });
  });

  group('Roue', () {
    test('2105 mm par défaut, pas de 5 mm, bornes 1800–2400', () {
      const c = ShiftingConfig();
      expect(c.wheelMm, ShiftingConfig.defaultWheelMm);
      expect(c.wheelMeters, closeTo(2.105, 1e-9));
      expect(ShiftingConfig.wheelStep(2105, 1), 2110);
      expect(ShiftingConfig.wheelStep(2096, 1), 2100);
      expect(ShiftingConfig.wheelStep(2096, -1), 2095);
      expect(ShiftingConfig.wheelStep(2400, 1), 2400);
      expect(ShiftingConfig.wheelStep(1800, -1), 1800);
    });

    test('la roue change le développement', () {
      final small = VirtualGears(config: const ShiftingConfig(wheelMm: 2000));
      final big = VirtualGears(config: const ShiftingConfig(wheelMm: 2200));
      expect(big.development() / small.development(), closeTo(1.1, 1e-9));
    });

    test('valeur enregistrée hors limites : ramenée dans les bornes', () {
      final c = ShiftingConfig.decode(const ShiftingConfig().copyWith(wheelMm: 9000).encode());
      expect(c.wheelMm, ShiftingConfig.maxWheelMm);
      final back = ShiftingConfig.decode('{"wheelMm":"x"}');
      expect(back.wheelMm, ShiftingConfig.defaultWheelMm);
    });
  });

  group('Triple plateau', () {
    const triple = ShiftingConfig(ratios: [1.0, 2.0, 3.0], doubleRing: true, smallRing: 30, midRing: 40);

    test('grand → milieu → petit → milieu → grand', () {
      final g = VirtualGears(config: triple);
      expect(triple.tripleRing, isTrue);
      expect(g.currentRing, 50);
      g.frontShift();
      expect(g.currentRing, 40);
      g.frontShift();
      expect(g.currentRing, 30);
      g.frontShift();
      expect(g.currentRing, 40);
      g.frontShift();
      expect(g.currentRing, 50);
    });

    test('le rapport suit le plateau', () {
      final g = VirtualGears(config: triple, initialGear: 2);
      final onBig = g.gearRatio();
      g.frontShift();
      expect(g.gearRatio(), closeTo(onBig * 40 / 50, 1e-9));
    });

    test('plateau du milieu hors du petit et du grand : pas de triple', () {
      expect(triple.copyWith(midRing: 30).tripleRing, isFalse);
      expect(triple.copyWith(midRing: 50).tripleRing, isFalse);
      expect(triple.copyWith(doubleRing: false).tripleRing, isFalse);
      final g = VirtualGears(config: triple.copyWith(midRing: 0));
      g.frontShift();
      expect(g.currentRing, 30);
    });

    test('nextMidRing : de « aucun » au petit + 1, puis dent par dent', () {
      expect(nextMidRing(triple.copyWith(midRing: 0), 1), 31);
      expect(nextMidRing(triple, 1), 41);
      expect(nextMidRing(triple.copyWith(midRing: 49), 1), 49);
      expect(nextMidRing(triple.copyWith(midRing: 31), -1), 0);
      expect(nextMidRing(triple.copyWith(midRing: 0), -1), 0);
      // Grand et petit collés : pas de place pour un milieu.
      expect(nextMidRing(triple.copyWith(ring: 31), 1), 0);
    });
  });

  group('ERG en % de la FTP', () {
    test('cibles en watts fixes par défaut', () {
      const c = ShiftingConfig(ergPreset1: 250, ergPreset2: 120);
      expect(c.ergPresetWatts(1, 300), 250);
      expect(c.ergPresetWatts(2, 300), 120);
    });

    test('en % : suivent la FTP', () {
      const c = ShiftingConfig(ergInPercent: true);
      expect(c.ergPresetWatts(1, 200), 210);
      expect(c.ergPresetWatts(2, 200), 110);
      expect(c.copyWith(ergPct1: 90).ergPresetWatts(1, 300), 270);
    });

    test('pas de 5 %, bornes 30–200 %', () {
      expect(ShiftingConfig.ergPctStep(105, 1), 110);
      expect(ShiftingConfig.ergPctStep(103, -1), 100);
      expect(ShiftingConfig.ergPctStep(200, 1), 200);
      expect(ShiftingConfig.ergPctStep(30, -1), 30);
      expect(const ShiftingConfig().copyWith(ergPct1: 500).ergPct1, ShiftingConfig.maxErgPct);
    });

    test('se sauvegarde et se relit', () {
      final c = ShiftingConfig.decode(const ShiftingConfig(ergInPercent: true, ergPct1: 95, ergPct2: 60).encode());
      expect((c.ergInPercent, c.ergPct1, c.ergPct2), (true, 95, 60));
    });
  });

  group('Mode Zone', () {
    test('watts bornés, inchangés sans zone', () {
      const z = ShiftingConfig(zone: true, zoneMin: 150, zoneMax: 220);
      expect(z.zoneClamp(100), 150);
      expect(z.zoneClamp(180), 180);
      expect(z.zoneClamp(400), 220);
      expect(const ShiftingConfig().zoneClamp(400), 400);
    });

    test('au moins 10 W d’écart, dans 50–1000 W', () {
      final c = const ShiftingConfig().copyWith(zoneMin: 300, zoneMax: 200);
      expect(c.zoneMin, 190);
      expect(c.zoneMax, 200);
      final d = const ShiftingConfig().copyWith(zoneMin: 0, zoneMax: 5000);
      expect((d.zoneMin, d.zoneMax), (50, 1000));
      final back = ShiftingConfig.decode('{"zone":true,"zoneMin":400,"zoneMax":100}');
      expect(back.zone, isTrue);
      expect(back.zoneMax - back.zoneMin, greaterThanOrEqualTo(10));
    });

    test('le trainer reçoit les watts de la route, bornés', () {
      final sent = <Uint8List>[];
      final p = VirtualShiftingProxy(log: (_) {});
      p.sendToTrainer = (cmd) async => sent.add(cmd);
      p.configure(const ShiftingConfig(control: 'grade', cadenceFilter: false, zone: true, zoneMin: 150, zoneMax: 220));
      expect(p.control, 'power');
      p.handleControlPoint(Ftms.simulation(gradePercent: 12));
      p.handleBikeData(bikeData(90, 200));
      expect(powerOf(sent.last), 220);
      p.handleControlPoint(Ftms.simulation(gradePercent: -8));
      p.handleBikeData(bikeData(90, 200));
      expect(powerOf(sent.last), 150);
    });

    test('trainer sans ERG : le mode Zone ne force rien', () {
      final p = VirtualShiftingProxy(log: (_) {});
      p.trainer.caps.value = const TrainerCaps(power: false);
      p.configure(const ShiftingConfig(control: 'grade', zone: true));
      expect(p.control, 'grade');
    });
  });

  group('Trainer muet', () {
    test('StallWatch : 15 s de silence en pédalant', () {
      final w = StallWatch();
      final t = DateTime(2026, 12, 29, 18);
      expect(w.stalled(t), isFalse); // rien reçu
      w.data(moving: true, now: t);
      expect(w.stalled(t.add(const Duration(seconds: 14))), isFalse);
      expect(w.stalled(t.add(StallWatch.silence)), isTrue);
      w.reset();
      expect(w.stalled(t.add(const Duration(minutes: 1))), isFalse);
    });

    test('à l’arrêt (roue immobile), on ne relance pas', () {
      final w = StallWatch();
      final t = DateTime(2026, 12, 29, 18);
      w.data(moving: false, now: t);
      expect(w.stalled(t.add(const Duration(minutes: 5))), isFalse);
    });

    test('checkStall : relance une seule fois, et seulement connecté', () {
      final lines = <String>[];
      final got = <Uint8List>[];
      final c = TrainerClient(log: lines.add, onBikeData: got.add);
      var now = DateTime(2026, 12, 29, 18);
      c.clock = () => now;
      c.gotBikeData(bikeData(90, 200));
      expect(got, hasLength(1)); // la trame est bien transmise
      now = now.add(const Duration(seconds: 20));
      expect(c.checkStall(), isFalse); // pas connecté
      c.state.value = LinkState.connected;
      expect(c.checkStall(), isTrue);
      expect(lines.last, contains('muet'));
      expect(c.checkStall(), isFalse); // déjà relancé
    });
  });

  group('Terrain libre', () {
    test('pente par 0,5 %, de −10 à +20 ; vent par 5 km/h, ±40', () {
      const t = Terrain();
      expect(t.stepGrade(1).grade, 0.5);
      expect(const Terrain(grade: 20).stepGrade(1).grade, 20);
      expect(const Terrain(grade: -10).stepGrade(-1).grade, -10);
      expect(const Terrain(grade: 2.3).stepGrade(1).grade, 3.0);
      expect(t.stepWind(1).windKmh, 5);
      expect(const Terrain(windKmh: -40).stepWind(-1).windKmh, -40);
      expect(const Terrain(windKmh: 36).windMs, closeTo(10, 1e-9));
    });

    test('le trainer reçoit la pente et le vent, les vitesses jouent', () {
      fakeAsync((async) {
        final sent = <Uint8List>[];
        final p = VirtualShiftingProxy(log: (_) {});
        p.sendToTrainer = (c) async => sent.add(c);
        p.configure(const ShiftingConfig(control: 'grade'));
        expect(p.startTerrain(const Terrain(grade: 4)), isFalse); // pas de trainer
        p.trainer.state.value = LinkState.connected;
        expect(p.startTerrain(const Terrain(grade: 4, windKmh: 18)), isTrue);
        final first = SimulationParams.parse(sent.last)!;
        // 18 km/h de face = 5 m/s (les vitesses peuvent l’ajuster un peu).
        expect(first.wind, closeTo(5, 0.5));
        p.setTerrain(const Terrain(grade: 8, windKmh: 18));
        final steeper = SimulationParams.parse(sent.last)!;
        expect(steeper.gradePercent, greaterThan(first.gradePercent));
        // Une vitesse plus dure : la pente envoyée monte.
        p.shift(3);
        expect(SimulationParams.parse(sent.last)!.gradePercent, greaterThan(steeper.gradePercent));
        p.stopTerrain();
        expect(p.terrain.value, isNull);
        expect(sent.last, Ftms.simulation(gradePercent: 0));
      });
    });

    test('ERG, séance ou appli : le terrain s’arrête', () {
      fakeAsync((async) {
        final p = VirtualShiftingProxy(log: (_) {});
        p.sendToTrainer = (c) async {};
        p.trainer.state.value = LinkState.connected;
        p.startTerrain(const Terrain(grade: 3));
        p.startFixedErg(150);
        expect(p.terrain.value, isNull);
        p.stopFixedErg();
        p.startTerrain(const Terrain(grade: 3));
        p.handleControlPoint(Ftms.simulation(gradePercent: 1));
        expect(p.terrain.value, isNull);
      });
    });

    test('pas de relais pendant le terrain', () {
      fakeAsync((async) {
        final sent = <Uint8List>[];
        final p = VirtualShiftingProxy(log: (_) {});
        p.sendToTrainer = (c) async => sent.add(c);
        p.configure(const ShiftingConfig(relay: true, control: 'grade'));
        p.trainer.state.value = LinkState.connected;
        p.startTerrain(const Terrain(grade: 5));
        expect(p.shift(2), isTrue);
      });
    });
  });

  group('Miles', () {
    test('km par défaut, miles au choix', () {
      expect(speedText(32.2), '32,2 km/h');
      expect(distanceText(12345), '12,3 km');
      useMiles.value = true;
      expect(speedText(32.18688), '20,0 mph');
      expect(distanceText(1609.344 * 7.6), '7,6 mi');
      expect(distanceValue(0), 0);
      expect(speedUnit, 'mph');
      expect(distanceUnit, 'mi');
    });

    test('le parcours se décrit dans l’unité choisie', () {
      final r = GpxRoute.parseGpx(
        '<gpx><trk><name>Col</name><trkseg>'
        '<trkpt lat="45.0" lon="6.0"><ele>100</ele></trkpt>'
        '<trkpt lat="45.01" lon="6.0"><ele>150</ele></trkpt>'
        '</trkseg></trk></gpx>',
      )!;
      expect(r.subtitle, contains('km'));
      useMiles.value = true;
      expect(r.subtitle, contains('mi'));
      expect(r.subtitle, contains('50 m de D+'));
    });

    testWidgets('réglage enregistré et relu', (tester) async {
      final app = await demo(tester, 'zwift');
      expect(app.miles, isFalse);
      await tester.runAsync(() => app.setMiles(true));
      expect(useMiles.value, isTrue);
      final again = await demo(tester, 'zwift', {'units.miles': true});
      expect(again.miles, isTrue);
      expect(useMiles.value, isTrue);
    });
  });

  group('Tacx Alpine (bêta)', () {
    test('reconnu par son nom avec numéro, pas les autres « Alpine »', () {
      expect(TacxAlpineDriver.matchesName('ALPINE 12345'), isTrue);
      expect(TacxAlpineDriver.matchesName('TACX ALPINE 7'), isTrue);
      expect(TacxAlpineDriver.matchesName('ALPINE'), isFalse);
      expect(TacxAlpineDriver.matchesName('ALPINE CDE-W296BT'), isFalse);
    });

    test('direction : dixièmes de %, négatif à gauche chez l’Alpine', () {
      final d = TacxAlpineDriver();
      // −40,0 % (à gauche) : −400 = 0xFE70
      expect(d.decode(TacxAlpineDriver.steering, _b([0x00, 0x70, 0xFE])), [press('left')]);
      expect(d.angle, 40);
      expect(d.decode(TacxAlpineDriver.steering, _b([0x00, 0x00, 0x00])), [release('left')]);
      // +25,0 % (à droite) : 250 = 0x00FA
      expect(d.decode(TacxAlpineDriver.steering, _b([0x00, 0xFA, 0x00])), [press('right')]);
      // Trame trop courte : ignorée.
      expect(d.decode(TacxAlpineDriver.steering, _b([0x00, 0x01])), isEmpty);
    });

    test('commande de pente : [0x1b, manuel, pente × 100]', () {
      expect(alpineGradeCommand(5), [0x1b, 0x01, 0xF4, 0x01]);
      expect(alpineGradeCommand(-2.5), [0x1b, 0x01, 0x06, 0xFF]);
      expect(alpineGradeCommand(40), [0x1b, 0x01, 0xC4, 0x09]); // bornée à 25 %
    });

    test('réponse et pente rapportée', () {
      final d = TacxAlpineDriver();
      expect(TacxAlpineDriver.ackCode(_b([0x20, 0x1b, 0x01])), 1);
      expect(TacxAlpineDriver.ackCode(_b([0x20, 0x05, 0x01])), isNull);
      expect(d.handleAck(1, 3), isTrue);
      expect(d.handleAck(3, 3), isFalse);
      expect(d.lastRefusal, contains('refusée'));
      // 7,5 % = 75 dixièmes
      d.decode(TacxAlpineDriver.setpoint, _b([0x00, 0x01, 75, 0x00]));
      expect(d.reportedGrade.value, 7.5);
      d.decode(TacxAlpineDriver.setpoint, _b([0x00]));
      expect(d.reportedGrade.value, 7.5);
    });

    test('suit la pente de l’appli comme le Rizer', () {
      expect(TacxAlpineDriver(), isA<GradeFollower>());
      expect(EliteRizerDriver(), isA<GradeFollower>());
      expect(TacxAlpineDriver().follower.max, 25);
    });
  });

  group('Wattbike Atom (bêta)', () {
    test('reconnu par son nom', () {
      expect(WattbikeAtomDriver.matchesName('WATTBIKEATOM123456'), isTrue);
      expect(WattbikeAtomDriver.matchesName('WATTBIKE ATOM'), isTrue);
      expect(WattbikeAtomDriver.matchesName('WATTBIKE PRO'), isFalse);
    });

    test('appui, double appui, appui long', () {
      final d = WattbikeAtomDriver();
      expect(d.decode(_any, _b([0x07, 0x01, 0xC9, 0x02, 0x01])), [press('plus'), release('plus')]);
      expect(d.decode(_any, _b([0x08, 0x01, 0xC9, 0x04, 0x02])), [
        press('minus'),
        release('minus'),
        press('minus'),
        release('minus'),
      ]);
      expect(d.decode(_any, _b([0x09, 0x01, 0xC9, 0x01, 0x04])), [press('actionLong'), release('actionLong')]);
      expect(d.defaultClicks, {'plus': 'shiftUp', 'minus': 'shiftDown'});
      expect(d.buttons.map((b) => b.id), containsAll(['plusLong', 'minusLong', 'actionLong']));
    });

    test('vitesse du vélo, données de sortie, trames abîmées : ignorées', () {
      final d = WattbikeAtomDriver();
      expect(d.decode(_any, _b([0x01, 0x01, 0xB6, 0x05])), isEmpty);
      expect(d.decode(_any, _b([0x01, 0x01, 0xC9, 0x08, 0x01])), isEmpty); // bouton inconnu
      expect(d.decode(_any, _b([0x01, 0x01, 0xC9, 0x02, 0x08])), isEmpty); // geste inconnu
      expect(d.decode(_any, _b([0x01, 0x01, 0xC9])), isEmpty);
    });
  });

  group('Regarder sur le côté (0x1C)', () {
    test('valeur : 0x80 au centre, 0x02 à 0xFE', () {
      expect(ObcProtocol.lookValue(0), 0x80);
      expect(ObcProtocol.lookValue(1), 0xFE);
      expect(ObcProtocol.lookValue(-1), 0x02);
      expect(ObcProtocol.lookValue(5), 0xFE);
      expect(ObcProtocol.lookValue(0.5), 0x80 + 63);
      expect(ObcProtocol.lookAmount([-0.4, 0.9]), closeTo(0.5, 1e-9));
      expect(ObcProtocol.lookAmount([0.8, 0.8]), 1);
    });

    test('boutons de l’appli lus dans « infos appli »', () {
      final id = 'panoroad'.codeUnits;
      final v = '1.0'.codeUnits;
      expect(ObcProtocol.appButtons([0x04, 0x01, id.length, ...id, v.length, ...v, 3, 0x01, 0x02, 0x1C]), [
        0x01,
        0x02,
        0x1C,
      ]);
      expect(ObcProtocol.appButtons([0x04, 0x01, id.length, ...id, v.length, ...v, 0]), isEmpty);
      expect(ObcProtocol.appButtons([0x04, 0x01, id.length, ...id]), isNull); // ancienne forme
      expect(ObcProtocol.appButtons([0x04, 0x01, id.length, ...id, v.length, ...v, 9, 0x01]), isNull);
    });

    test('palettes Zwift Play : course de 0 à 1', () {
      final d = ZwiftPlayDriver(left: false);
      final got = <(String, double)>[];
      d.onPaddle = (side, t) => got.add((side, t));
      const released = [0x10, 1, 0x18, 1, 0x20, 1, 0x28, 1, 0x30, 1, 0x38, 1];
      d.decode(_any, _b([0x07, ...released, 0x40, ...varint(zigzag(-50))]));
      expect(got.last, ('right', 0.5));
      d.decode(_any, _b([0x07, ...released]));
      expect(got.last, ('right', 0.0));
      expect(d.analogSideOf('paddleIn'), 'right');
      expect(d.analogSideOf('a'), isNull);
    });

    test('palettes Zwift Ride : les deux côtés, au repos si absents', () {
      final d = ZwiftRideDriver(ZwiftIds.rideService);
      final got = <String, double>{};
      d.onPaddle = (side, t) => got[side] = t;
      const none = 0x3FFFF;
      final left = [0x08, 0x00, 0x10, ...varint(zigzag(30))];
      d.decode(_any, _b([0x23, 0x08, ...varint(none), 0x1a, left.length, ...left]));
      expect(got, {'left': 0.3, 'right': 0.0});
      expect(d.analogSideOf('paddleRightOut'), 'right');
      expect(ZwiftClickV2Driver(ZwiftIds.rideService).analogButtons, isEmpty);
    });

    testWidgets('proposé seulement en OpenBikeControl, et la palette ne presse rien', (tester) async {
      expect((await demo(tester, 'zwift')).supportedActions, isNot(contains(ShiftAction.lookAround)));
      final app = await demo(tester, 'panoroad');
      expect(app.supportedActions, contains(ShiftAction.lookAround));
      expect(app.perform(ShiftAction.lookAround), isTrue);
    });

    testWidgets('la vue suit la palette quand l’appli liste 0x1C', (tester) async {
      final app = await demo(tester, 'panoroad');
      final out = <List<int>>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('shiftlink/obc');
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'send') out.add((call.arguments as Map)['data'] as List<int>);
        return call.method == 'start' ? true : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.runAsync(app.obc.startBluetooth);
      Future<void> fromApp(String method, Object args) => tester.runAsync(
        () => messenger.handlePlatformMessage(
          'shiftlink/obc',
          const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
          (_) {},
        ),
      );
      await fromApp('client', {'name': 'Panoroad'});
      final id = 'panoroad'.codeUnits;
      await fromApp('received', [0x04, 0x01, id.length, ...id, 1, 0x31, 2, 0x01, 0x1C]);
      expect(app.obc.wantsLookAround, isTrue);

      final c = ConnectedController(
        BluetoothDevice.fromId('AA:BB:CC:DD:EE:03'),
        ZwiftPlayDriver(left: true),
        'Zwift Play',
      );
      // Pas réglée : rien ne part.
      app.onPaddle(c, 'left', 0.5);
      expect(out, isEmpty);
      await tester.runAsync(() => app.keymap.set(c.driver, 'paddleOut', Gesture.click, ShiftAction.lookAround));
      app.onPaddle(c, 'left', 0.5);
      expect(out.last, [0x01, 0x1C, 0x80 - 63]);
      app.onPaddle(c, 'left', 0.5);
      expect(out, hasLength(1)); // même valeur : pas renvoyée
      app.onPaddle(c, 'left', 0);
      expect(out.last, [0x01, 0x1C, 0x80]);
    });

    testWidgets('appli qui ne liste pas 0x1C : rien ne part', (tester) async {
      final app = await demo(tester, 'panoroad');
      expect(app.obc.wantsLookAround, isFalse);
      expect(app.obc.lookAround(0.5), isFalse);
    });
  });

  test('chaque texte nouveau est traduit', () {
    for (final lang in ['en', 'de', 'es', 'it', 'nl', 'pl', 'pt', 'zh']) {
      setLanguage(lang, 'fr');
      for (final k in [
        'Vitesses par appui',
        'Nom de la manette',
        'Roue (circonférence, mm)',
        'Plateau du milieu (0 = aucun)',
        'En % de ma FTP',
        'Mode Zone',
        'Terrain libre',
        'Regarder sur le côté',
        'Tacx Alpine (bêta)',
        'Wattbike Atom (bêta)',
      ]) {
        expect(tr(k), isNot(k), reason: '$lang : $k');
      }
      expect(tr('Vent de face'), isNot('Vent de face'));
      expect(tr('Vent de dos'), isNot('Vent de dos'));
    }
  });
}
