import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

const _aeris = MelvorId('melvorF:Aeris');
const _glacia = MelvorId('melvorF:Glacia');

void main() {
  GlobalState town(UiTester t, {required int gp}) => GlobalState.test(
    t.registries,
    currencies: {Currency.gp: gp},
    township: TownshipState(registry: t.registries.township, worshipId: _aeris),
  );

  testScreen('changing deity is one tap from the dialog and costs GP', (
    t,
  ) async {
    await t.pumpRoute('/township', town(t, gp: GlobalState.worshipChangeCost));
    expect(find.textContaining('(Aeris)'), findsOneWidget);

    await t.tap(find.text('Change deity'));
    await t.tap(find.text('Glacia'));

    expect(t.store.state.township.worshipId, _glacia);
    expect(t.store.state.gp, 0);
  });

  testScreen('without the GP each deity says why it is locked', (t) async {
    await t.pumpRoute('/township', town(t, gp: 0));

    await t.tap(find.text('Change deity'));
    expect(find.textContaining('to change deity'), findsWidgets);

    await t.tap(find.text('Glacia'));
    expect(t.store.state.township.worshipId, _aeris);
  });
}
