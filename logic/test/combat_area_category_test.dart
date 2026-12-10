import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  const combatAreas = MelvorId('melvorD:CombatAreas');
  const dungeons = MelvorId('melvorD:Dungeons');
  const slayerAreas = MelvorId('melvorF:SlayerAreas');
  const strongholds = MelvorId('melvorF:Strongholds');

  group('CombatAreaCategories', () {
    MelvorId? categoryOf(String areaId) =>
        testRegistries.combat.areaCategories.categoryOf(MelvorId(areaId));

    test('maps each area to the category that lists it', () {
      expect(categoryOf('melvorD:Farmlands'), combatAreas);
      expect(categoryOf('melvorD:Chicken_Coop'), dungeons);
      expect(categoryOf('melvorF:Penumbra'), slayerAreas);
      expect(categoryOf('melvorF:StrongholdOfTheUndead'), strongholds);
    });

    test('includes areas the data packages add to a category', () {
      // melvorFull patches its dungeons into melvorD:Dungeons.
      expect(categoryOf('melvorF:Miolite_Caves'), dungeons);
    });

    test('orders unlisted areas last', () {
      final categories = testRegistries.combat.areaCategories;
      expect(
        categories.orderOf(const MelvorId('melvorD:Farmlands')),
        lessThan(categories.orderOf(const MelvorId('melvorD:Chicken_Coop'))),
      );
      expect(
        categories.orderOf(const MelvorId('test:Nowhere')),
        greaterThan(categories.orderOf(const MelvorId('melvorF:Penumbra'))),
      );
    });
  });

  group('damageDealtToMonstersInArea', () {
    // Player.getDamageModifiers (player.js) adds damageDealtToMonstersInArea
    // queried with CombatManager.areaModQuery: the selected area's category
    // (CombatArea.setCategory, combatAreas.js), or nothing with no area.
    const progress = CombatProgressState(
      monsterHp: 10,
      playerAttackTicksRemaining: 10,
      monsterAttackTicksRemaining: 10,
    );

    GlobalState fightIn(CombatContext context) => GlobalState.test(
      testRegistries,
      equipment: ringWithModifier(
        'damageDealtToMonstersInArea',
        6,
        scope: const ModifierScope(categoryId: dungeons),
      ),
      activeActivity: CombatActivity(
        context: context,
        progress: progress,
        progressTicks: 0,
        totalTicks: 10,
      ),
    );

    int damageDealtPercent(GlobalState state) => state
        .createCombatModifierProvider(conditionContext: ConditionContext.empty)
        .totalDamageDealtModifier(
          isBoss: false,
          isFightingSlayerTask: false,
          areaCategoryId: state.fightAreaCategoryId,
        );

    const inDungeon = SequenceCombatContext(
      sequenceType: SequenceType.dungeon,
      sequenceId: MelvorId('melvorD:Chicken_Coop'),
      currentMonsterIndex: 0,
      monsterIds: [MelvorId('melvorD:Chicken')],
    );
    const inCombatArea = MonsterCombatContext(
      monsterId: MelvorId('melvorD:Cow'),
    );

    test('the fight area category follows the combat context', () {
      expect(fightIn(inDungeon).fightAreaCategoryId, dungeons);
      expect(fightIn(inCombatArea).fightAreaCategoryId, combatAreas);
      expect(
        fightIn(
          const SlayerAreaCombatContext(
            slayerAreaId: MelvorId('melvorF:Penumbra'),
            monsterId: MelvorId('melvorF:Mummy'),
          ),
        ).fightAreaCategoryId,
        slayerAreas,
      );
      expect(GlobalState.test(testRegistries).fightAreaCategoryId, isNull);
    });

    test('applies in an area of its category', () {
      expect(damageDealtPercent(fightIn(inDungeon)), 6);
    });

    test('does not apply in an area of another category', () {
      expect(damageDealtPercent(fightIn(inCombatArea)), 0);
    });

    test('does not apply outside any area', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier(
          'damageDealtToMonstersInArea',
          6,
          scope: const ModifierScope(categoryId: dungeons),
        ),
      );
      expect(state.fightAreaCategoryId, isNull);
      expect(damageDealtPercent(state), 0);
    });
  });
}
