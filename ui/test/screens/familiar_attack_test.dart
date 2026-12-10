import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  GlobalState withTablet(UiTester t, String tabletId) => GlobalState.test(
    t.registries,
    equipment: Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {
        EquipmentSlot.summon1: t.registries.items.byId(MelvorId(tabletId)),
      },
      summonCounts: const {EquipmentSlot.summon1: 10},
    ),
  );

  testScreen('a combat familiar shows its attack bar and max hit', (t) async {
    await t.pumpRoute(
      '/combat',
      withTablet(t, 'melvorF:Summoning_Familiar_Wolf'),
    );
    expect(find.text('Familiar'), findsOneWidget);
    expect(find.text('Familiar Max Hit'), findsOneWidget);
    expect(find.text('59'), findsOneWidget);
  });

  testScreen('a skilling familiar shows no familiar attack', (t) async {
    await t.pumpRoute(
      '/combat',
      withTablet(t, 'melvorF:Summoning_Familiar_Ent'),
    );
    expect(find.text('Familiar'), findsNothing);
    expect(find.text('Familiar Max Hit'), findsNothing);
  });
}
