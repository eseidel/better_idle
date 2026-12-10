import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/action_grid.dart' show levelRequirementText;

import '../helpers/ui_harness.dart';

void main() {
  // The label words GlobalState.actionLock; the UI decides nothing itself.
  testScreen('labels each kind of lock', (t) async {
    final registries = t.registries;
    final state = GlobalState.test(registries);
    final magic = registries.woodcutting.byId(const MelvorId('melvorD:Magic'))!;
    expect(levelRequirementText(state, magic), 'Level ${magic.unlockLevel}');

    final dragonite = registries.mining.actions.firstWhere(
      (a) => a.name == 'Dragonite',
    );
    final miner = GlobalState.test(
      registries,
      skillStates: const {
        Skill.mining: SkillState(xp: 13034431, masteryPoolXp: 0),
      },
    );
    expect(levelRequirementText(miner, dragonite), 'Total Mastery 270');

    final abyssia = registries.woodcutting.byId(
      const MelvorId('melvorItA:Abyssia'),
    )!;
    final woodcutter = GlobalState.test(
      registries,
      skillStates: const {
        Skill.woodcutting: SkillState(xp: 13034431, masteryPoolXp: 0),
      },
    );
    expect(
      levelRequirementText(woodcutter, abyssia),
      registries.realms[Realm.abyssal]!.name,
    );
  }, expansions: {Expansion.intoTheAbyss});

  testScreen('Alt. Magic shows a locked spell by its level', (t) async {
    final locked = t.registries.altMagic.actions.firstWhere(
      (a) => a.unlockLevel > 1,
    );
    await t.pumpRoute('/alt_magic', GlobalState.test(t.registries));
    expect(find.text(' Level ${locked.unlockLevel}'), findsWidgets);
  });
}
