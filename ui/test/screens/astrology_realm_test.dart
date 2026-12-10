import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Astrology page's realm picker and an abyssal constellation's
/// modifier shop (astrologyMenus.js abyssal modifiers).
void main() {
  const corruptedDeedree = MelvorId('melvorItA:CorruptedDeedree');

  GlobalState astrologer(Registries registries) => GlobalState.test(
    registries,
    skillStates: {
      Skill.astrology: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(5),
      ),
    },
    inventory: Inventory.fromItems(registries.items, [
      ItemStack(
        registries.items.byId(const MelvorId('melvorItA:Abyssal_Stardust')),
        count: 60,
      ),
    ]),
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  testScreen('the Abyssal realm lists abyssal constellations', (t) async {
    await t.pumpRoute('/astrology', astrologer(t.registries));
    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    expect(find.text('Corrupted Deedree'), findsOneWidget);
    expect(find.text('Deedree'), findsNothing);
  }, expansions: {Expansion.intoTheAbyss});

  testScreen('an abyssal constellation sells abyssal modifiers', (t) async {
    final store = await t.pumpRoute(
      '/astrology/${corruptedDeedree.fullId}',
      astrologer(t.registries),
    );
    // Abyssal Stardust is the only stardust shown.
    expect(find.text('Your Stardust'), findsOneWidget);
    // The second modifier needs mastery 40 and Woodcutting abyssal level 15.
    expect(find.text('Woodcutting abyssal level 15'), findsOneWidget);

    await t.tap(find.text('Buy').first);
    final levels = store.state.astrology.stateFor(corruptedDeedree);
    expect(levels.levelFor(AstrologyModifierType.abyssal, 0), 1);
  }, expansions: {Expansion.intoTheAbyss});
}
