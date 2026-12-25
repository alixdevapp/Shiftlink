// 2.30 : MyWhoosh en ERG (OpenBikeControl) ne le dit pas à ShiftLink. L'interrupteur
// « Je roule en ERG » de l'écran Rouler fait envoyer Intensité + / − au lieu des vitesses.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiftlink/src/actions.dart';
import 'package:shiftlink/src/app_state.dart';

void main() {
  Future<AppState> mywhoosh(WidgetTester tester, String target) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'target': target, 'onboarded': true, 'language': 'fr'});
    final app = AppState(demo: true);
    await tester.runAsync(app.init);
    return app;
  }

  testWidgets('MyWhoosh OpenBikeControl : l’interrupteur est proposé, éteint au départ', (tester) async {
    final app = await mywhoosh(tester, 'mywhoosh');
    expect(app.canAppErg, isTrue);
    expect(app.appErg.value, isFalse);
  });

  testWidgets('ERG allumé : + et − partent en Intensité + / −, pas en vitesse', (tester) async {
    final app = await mywhoosh(tester, 'mywhoosh');
    app.setAppErg(true);
    app.logs.clear();
    app.shift(1);
    app.shift(-1);
    // MyWhoosh n'est pas relié dans le test : les deux appuis sont notés comme non envoyés.
    expect(app.logs.any((l) => l.contains(ShiftAction.ergUp.label)), isTrue);
    expect(app.logs.any((l) => l.contains(ShiftAction.ergDown.label)), isTrue);
    app.setAppErg(false);
    app.logs.clear();
    app.shift(1);
    expect(app.logs.any((l) => l.contains(ShiftAction.ergUp.label)), isFalse);
  });

  testWidgets('ShiftLink pilote le trainer : pas d’interrupteur (l’ERG se voit tout seul)', (tester) async {
    final app = await mywhoosh(tester, 'mywhooshProxy');
    expect(app.canAppErg, isFalse);
  });
}
