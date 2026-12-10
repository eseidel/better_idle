import 'package:logic/logic.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Into the Abyss's labs give the player conditional modifiers while they
/// deal Abyssal damage, scaled by copies and efficiency like any building's
/// modifiers (township.js `computeProvidedStats` and
/// `setBuildingProvidedStatsMultiplier`, statProvider.js `addStatObject`).
void main() {
  late Registries abyss;
  const voids = MelvorId('melvorItA:Ethereal_Voids');
  const combatLab = MelvorId('melvorItA:Abyssal_Combat_Lab');
  const slayerLab = MelvorId('melvorItA:Slayer_Research_Lab');

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  GlobalState town(Map<MelvorId, BuildingState> buildings) => GlobalState.test(
    abyss,
    township: TownshipState(
      registry: abyss.township,
      biomes: {voids: BiomeState(buildings: buildings)},
    ),
  );

  ModifierProvider provider(GlobalState state, DamageType damageType) =>
      state.createCombatModifierProvider(
        conditionContext: ConditionContext(playerDamageType: damageType),
      );

  test('the labs parse their DamageType conditional modifiers', () {
    final lab = abyss.township.buildingById(combatLab)!;
    final conditional = lab.conditionalModifiers.single;
    final condition = conditional.condition as DamageTypeCondition;
    expect(condition.damageType, const MelvorId('melvorItA:Abyssal'));
    expect(
      conditional.modifiers.byName('damageDealtToAllMonsters')?.totalValue,
      0.25,
    );
  });

  test('a combat lab adds damage only with abyssal attacks', () {
    final state = town({combatLab: const BuildingState(count: 4)});
    expect(provider(state, DamageType.abyssal).damageDealtToAllMonsters, 1);
    expect(provider(state, DamageType.normal).damageDealtToAllMonsters, 0);
    expect(provider(town({}), DamageType.abyssal).damageDealtToAllMonsters, 0);
  });

  test('efficiency scales it, but each biome with a lab counts once', () {
    // Math.max(1, count * efficiency / 100).
    final worn = town({
      combatLab: const BuildingState(count: 4, efficiency: 50),
    });
    expect(provider(worn, DamageType.abyssal).damageDealtToAllMonsters, 0.5);
    final ruined = town({
      combatLab: const BuildingState(count: 1, efficiency: 0),
    });
    expect(provider(ruined, DamageType.abyssal).damageDealtToAllMonsters, 0.25);
  });

  test('a slayer lab adds Abyssal Slayer Coins from task monsters', () {
    final state = town({slayerLab: const BuildingState(count: 2)});
    expect(
      provider(
        state,
        DamageType.abyssal,
      ).currencyGainFromSlayerTaskMonsterDrops(
        currency: Currency.abyssalSlayerCoins,
      ),
      1,
    );
  });

  test('building a lab rebuilds the modifier table', () {
    final before = town({});
    final after = before.copyWith(
      township: before.township.copyWith(
        biomes: {
          voids: BiomeState(
            buildings: {combatLab: const BuildingState(count: 1)},
          ),
        },
      ),
    );
    expect(identical(before.modifierTable, after.modifierTable), isFalse);
    expect(after.modifierTable.gearConditionalModifiers, hasLength(1));
  });

  test('scaling keeps negative values to the copy count', () {
    const conditional = ConditionalModifier(
      condition: DamageTypeCondition(
        character: ConditionCharacter.player,
        damageType: MelvorId('melvorItA:Abyssal'),
      ),
      modifiers: ModifierDataSet([
        ModifierData(name: 'a', entries: [ModifierEntry(value: 2)]),
        ModifierData(name: 'b', entries: [ModifierEntry(value: -2)]),
      ]),
    );
    final scaled = conditional.scaled(1.5, negative: 3).modifiers;
    expect(scaled.byName('a')!.totalValue, 3);
    expect(scaled.byName('b')!.totalValue, -6);
  });
}
