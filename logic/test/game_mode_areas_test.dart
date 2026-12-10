import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Areas whose rules change with the game mode: Ancient Relics chains its
/// dungeons and adds rewards to them (melvorExpansion2's `modifications`,
/// `CombatArea.gamemodeEntryRequirements` and `Dungeon.gamemodeRewards` in
/// combatAreas.js).
void main() {
  late Registries aod;
  late GameMode ancientRelics;

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
    ancientRelics = aod.gameModes.byId(
      const MelvorId('melvorAoD:AncientRelics'),
    );
  });

  Dungeon dungeon(String id) => aod.combat.dungeons.byId(MelvorId(id));

  GlobalState inMode(GameMode? mode) =>
      GlobalState.test(aod, gameMode: mode ?? aod.gameModes.standard);

  test('Ancient Relics opens Golem Territory with Frozen Cove, not a '
      'tablet', () {
    final golems = dungeon('melvorAoD:Golem_Territory');
    expect(inMode(null).entryRequirementsOf(golems), [
      isA<ItemFoundRequirement>(),
    ]);
    final relics = inMode(ancientRelics).entryRequirementsOf(golems);
    expect(relics, hasLength(1));
    expect(
      relics.single,
      isA<DungeonCompletionRequirement>().having(
        (r) => r.dungeonId,
        'dungeonId',
        const MelvorId('melvorD:Frozen_Cove'),
      ),
    );
    final cleared = inMode(
      ancientRelics,
    ).copyWith(dungeonCompletions: {const MelvorId('melvorD:Frozen_Cove'): 1});
    expect(cleared.meetsEntryRequirements(golems), isTrue);
  });

  test("a dungeon's unlock requirement still applies in the mode", () {
    // Into the Mist: unlocked by Fire God Dungeon; Ancient Relics drops
    // its Slayer 90 entry requirement and asks for Fire God again.
    final mist = dungeon('melvorF:Into_the_Mist');
    final standard = inMode(null).entryRequirementsOf(mist);
    expect(standard.whereType<SkillLevelRequirement>(), isNotEmpty);
    final relics = inMode(ancientRelics).entryRequirementsOf(mist);
    expect(relics.whereType<SkillLevelRequirement>(), isEmpty);
    expect(
      relics.whereType<DungeonCompletionRequirement>().map((r) => r.dungeonId),
      [const MelvorId('melvorF:Fire_God_Dungeon')],
    );
  });

  test('Ancient Relics adds rewards to a dungeon completion', () {
    const coop = MelvorId('melvorD:Chicken_Coop');
    const foodBox = MelvorId('melvorF:Food_Box_I');
    expect(dungeon(coop.fullId).rewardItemIdsIn(ancientRelics.id), [
      ...dungeon(coop.fullId).rewardItemIds,
      foodBox,
    ]);

    int foodBoxesAfterCoop(GameMode? mode) {
      final builder = StateUpdateBuilder(inMode(mode))
        ..completeSequence(
          SequenceCombatContext(
            sequenceType: SequenceType.dungeon,
            sequenceId: coop,
            currentMonsterIndex: 0,
            monsterIds: dungeon(coop.fullId).monsterIds,
          ),
          Random(0),
        );
      return builder.state.inventory.countById(foodBox);
    }

    expect(foodBoxesAfterCoop(null), 0);
    expect(foodBoxesAfterCoop(ancientRelics), 1);
  });
}
