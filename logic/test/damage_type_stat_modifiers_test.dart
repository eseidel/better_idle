// The player's stat modifiers that apply against the enemy's damage type
// in a fight: Into the Abyss's pets and agility obstacles give them
// against Abyssal.
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _levels = MonsterLevels(
  hitpoints: 10,
  attack: 50,
  strength: 50,
  defense: 50,
  ranged: 50,
  magic: 50,
);

const _abyssal = DamageTypeDefinition(
  type: DamageType.abyssal,
  name: 'Abyssal',
  resistanceName: 'Abyssal Resistance',
  resistanceCap: 75,
);

/// Answers damage-type-scoped lookups only for [damageType], like entries
/// scoped to it.
class _OnlyFor extends StubModifierProvider {
  _OnlyFor(this.damageType, super.values);

  final DamageType damageType;

  @override
  num damageTypeModifier(String name, DamageType type) =>
      type == damageType ? values[name] ?? 0 : 0;
}

PlayerCombatStats _stats(
  Map<String, num> modifiers, {
  CombatType? enemy,
  DamageTypeDefinition? damageType,
}) => PlayerCombatStats.compute(
  levels: _levels,
  attackStyle: AttackStyle.stab,
  bonuses: _OnlyFor(DamageType.abyssal, modifiers),
  enemyAttackType: enemy,
  enemyDamageType: damageType,
  numberMultiplier: 10,
);

void main() {
  setUpAll(loadTestRegistries);

  final base = _stats(const {}, enemy: CombatType.melee, damageType: _abyssal);

  // Character.getAccuracyModifier (an Into the Abyss pet: +10% against Abyssal).
  test('accuracyRatingAgainstDamageType', () {
    const mods = {'accuracyRatingAgainstDamageType': 10};
    expect(
      _stats(mods, enemy: CombatType.melee, damageType: _abyssal).accuracy,
      greaterThan(base.accuracy),
    );
    // A Normal-damage enemy, or out of a fight: no bonus.
    expect(_stats(mods, enemy: CombatType.melee).accuracy, base.accuracy);
    expect(_stats(mods, damageType: _abyssal).accuracy, base.accuracy);
  });

  // Character.getMaxHitModifier (an Into the Abyss pet: +5% against Abyssal).
  test('maxHitAgainstDamageType', () {
    const mods = {'maxHitAgainstDamageType': 50};
    expect(
      _stats(mods, enemy: CombatType.melee, damageType: _abyssal).maxHit,
      greaterThan(base.maxHit),
    );
    expect(_stats(mods, enemy: CombatType.melee).maxHit, base.maxHit);
    expect(_stats(mods, damageType: _abyssal).maxHit, base.maxHit);
  });

  // Player.getDamageModifiers: on a slayer task, for the target's type.
  test('damageDealtToDamageTypeSlayerTasks', () {
    final mods = _OnlyFor(DamageType.abyssal, const {
      'damageDealtToDamageTypeSlayerTasks': 10,
    });
    num total({required bool task, required DamageType target}) =>
        mods.targetDamageModifier(
          isBoss: false,
          isFightingSlayerTask: task,
          areaCategoryId: null,
          targetDamageType: target,
        );
    expect(total(task: true, target: DamageType.abyssal), 10);
    expect(total(task: false, target: DamageType.abyssal), 0);
    expect(total(task: true, target: DamageType.normal), 0);
  });

  // Character.modifyMaxHP: maxHitpointsAgainstDamageType joins the
  // percent while fighting (an Into the Abyss pet: +2% against Abyssal).
  group('maxHitpointsAgainstDamageType', () {
    test('adds to the max hitpoints percent', () {
      final mods = StubModifierProvider(const {'maxHitpoints': 10});
      expect(applyMaxHpModifiers(1000, mods, numberMultiplier: 10), 1100);
      expect(
        applyMaxHpModifiers(1000, mods, extraPercent: 2, numberMultiplier: 10),
        1120,
      );
    });

    test('only while an Abyssal monster is fought', () async {
      final ita = await loadCachedRegistries(
        expansions: {Expansion.intoTheAbyss},
      );
      final state = GlobalState.test(
        ita,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
        // cspell:disable-next-line
        unlockedPets: {const MelvorId('melvorItA:FelthPet')},
      );
      CombatActivity fighting(String monster, {Tick? spawnTicks}) =>
          CombatActivity(
            context: MonsterCombatContext(monsterId: MelvorId(monster)),
            progress: CombatProgressState(
              monsterHp: 10,
              playerAttackTicksRemaining: 10,
              monsterAttackTicksRemaining: 10,
              spawnTicksRemaining: spawnTicks,
            ),
            progressTicks: 0,
            totalTicks: 10,
          );
      final outside = state.maxPlayerHp;
      expect(outside, 990);
      expect(
        state
            .copyWith(activeActivity: fighting('melvorItA:AbyssalPlant'))
            .maxPlayerHp,
        // floor(990 * 1.02).
        1009,
      );
      // A Normal-damage monster, or the next one still spawning: no bonus.
      expect(
        state
            .copyWith(activeActivity: fighting('melvorItA:MutatingPlant'))
            .maxPlayerHp,
        outside,
      );
      expect(
        state
            .copyWith(
              activeActivity: fighting('melvorItA:AbyssalPlant', spawnTicks: 5),
            )
            .maxPlayerHp,
        outside,
      );
    });
  });
}
