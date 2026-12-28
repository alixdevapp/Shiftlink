// 2.32 : Panoroad (appli OpenBikeControl en Wi-Fi) a sa propre ligne, et l'action
// « Freiner » envoie le bouton OpenBikeControl 0x1A tant que le bouton est tenu.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/actions.dart';
import 'package:shiftlink/src/app_state.dart';
import 'package:shiftlink/src/gestures.dart';
import 'package:shiftlink/src/installed_apps.dart';
import 'package:shiftlink/src/outputs/obc_server.dart';

void main() {
  Future<AppState> demo(WidgetTester tester, String target) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'onboarded': true, 'language': 'fr', 'voice': false, 'target': target});
    final app = AppState(demo: true);
    await tester.runAsync(app.init);
    return app;
  }

  group('Panoroad', () {
    test('sa propre ligne, en OpenBikeControl', () {
      expect(TargetApp.pickable, contains(TargetApp.panoroad));
      expect(TargetApp.panoroad.transport, Transport.obc);
      expect(TargetApp.panoroad.base, TargetApp.panoroad);
      expect(TargetApp.panoroad.label, 'Panoroad');
      expect(InstalledApps.searchName(TargetApp.panoroad), 'Panoroad');
    });

    test('nom lu dans l’identifiant OpenBikeControl', () {
      expect(ObcProtocol.appName('panoroad'), 'Panoroad');
      expect(ObcProtocol.appName('Panoroad'), 'Panoroad');
      expect(ObcProtocol.appName('panoroad-android'), 'Panoroad');
    });

    test('identifiant inconnu ou vide : gardé tel quel', () {
      expect(ObcProtocol.appName('pano'), 'pano');
      expect(ObcProtocol.appName(''), '');
    });

    test('trame App Information de Panoroad', () {
      final id = 'panoroad'.codeUnits;
      expect(ObcProtocol.appId([0x04, 0x01, id.length, ...id]), 'panoroad');
      // Longueur annoncée plus grande que la trame : refusée.
      expect(ObcProtocol.appId([0x04, 0x01, 20, ...id]), isNull);
    });

    testWidgets('choisie dans l’assistant : vitesses et Freiner proposés', (tester) async {
      final app = await demo(tester, 'panoroad');
      expect(app.target, TargetApp.panoroad);
      expect(app.supportedActions, containsAll([ShiftAction.shiftUp, ShiftAction.brake, ShiftAction.steerLeft]));
    });
  });

  group('Freiner', () {
    test('action de pilotage tenue', () {
      expect(ShiftAction.byName('brake'), ShiftAction.brake);
      expect(ShiftAction.brake.group, ActionGroup.ride);
      expect(ShiftAction.brake.hold, isTrue);
      expect(ShiftAction.brake.repeat, isFalse);
      expect(ShiftAction.brake.label, 'Freiner');
    });

    test('bouton OpenBikeControl 0x1A, trames de la spécification', () {
      expect(ObcServer.buttons['brake'], 0x1A);
      // Appui = 0x01 (freinage à 100 %), relâchement = 0x00.
      expect(ObcProtocol.buttonState(0x1A, true), [0x01, 0x1A, 0x01]);
      expect(ObcProtocol.buttonState(0x1A, false), [0x01, 0x1A, 0x00]);
    });

    test('aucun autre bouton ne prend 0x1A', () {
      expect(ObcServer.buttons.values.where((v) => v == 0x1A), hasLength(1));
      expect(ObcServer.buttons.values.toSet(), hasLength(ObcServer.buttons.length));
    });

    testWidgets('pas proposé quand ShiftLink pilote le trainer ou sert de clavier', (tester) async {
      expect((await demo(tester, 'zwift')).supportedActions, isNot(contains(ShiftAction.brake)));
      expect((await demo(tester, 'rouvy')).supportedActions, isNot(contains(ShiftAction.brake)));
    });

    testWidgets('appli pas reliée : l’appui ne part pas', (tester) async {
      final app = await demo(tester, 'panoroad');
      expect(app.obc.isConnected, isFalse);
      expect(app.perform(ShiftAction.brake, Phase.start), isFalse);
      expect(app.perform(ShiftAction.brake, Phase.end), isFalse);
    });
  });
}
