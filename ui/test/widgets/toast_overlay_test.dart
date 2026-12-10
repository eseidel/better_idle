import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/services/toast_service.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Mining.rollForRandomGemVein notifies the player of the vein and its HP.
  testScreen('a located vein is announced', (t) async {
    await t.pumpRoute('/mining', t.state());
    toastService.showToast(
      const Changes.empty().copyWith(
        veinHpFound: const Counts<MelvorId>.empty().addCount(
          const MelvorId('melvorTotH:Onyx'),
          25,
        ),
      ),
    );
    await t.tester.pump();
    expect(find.text('Vein located: Onyx (+25 HP)'), findsOneWidget);
  }, expansions: {Expansion.throneOfTheHerald});
}
