// Throne of the Herald modifiers paid by hits: the player's on-hit
// currency and healing (Player.onHit), currency from a familiar's damage
// (Player.rewardCurrencyForSummonDamage) and prayer points from damage
// taken (Player.addPrayerPointsBasedOnDamage). All in player.js.
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A monster with [resistance]% gear resistance that never attacks first
/// (a 1000 s interval) unless [attacks], and drops nothing.
CombatAction _monster({int resistance = 0, bool attacks = false}) =>
    CombatAction(
      id: ActionId.test(Skill.combat, 'Target'),
      name: 'Target',
      levels: const MonsterLevels(
        hitpoints: 10000,
        attack: 99,
        strength: 1,
        defense: 1,
        ranged: 1,
        magic: 1,
      ),
      attackType: AttackType.melee,
      attackSpeed: attacks ? 2.4 : 1000,
      lootChance: 0,
      minGpDrop: 0,
      maxGpDrop: 0,
      equipmentStats: EquipmentStats({
        'damageReduction': resistance,
        if (attacks) 'stabAttackBonus': 2000,
      }),
    );

Item _ring(Map<String, List<ModifierEntry>> modifiers) => Item(
  id: const MelvorId('test:OnHitRing'),
  name: 'On Hit Ring',
  itemType: 'Equipment',
  sellsFor: 0,
  validSlots: const [EquipmentSlot.ring],
  modifiers: ModifierDataSet([
    for (final MapEntry(:key, :value) in modifiers.entries)
      ModifierData(name: key, entries: value),
  ]),
);

const _maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

Registries _registries(CombatAction monster) => Registries.test(
  actions: [monster],
  combat: CombatRegistry.test([monster]),
  combatEffects: testRegistries.combatEffects,
  items: testItems.all,
);

GlobalState _fighter(
  CombatAction monster,
  Item ring, {
  Map<EquipmentSlot, Item> extraGear = const {},
  Map<EquipmentSlot, int> summonCounts = const {},
  int lostHp = 0,
  bool onTask = false,
}) => GlobalState.test(
  _registries(monster),
  skillStates: const {
    Skill.hitpoints: _maxed,
    Skill.attack: _maxed,
    Skill.strength: _maxed,
    Skill.defence: _maxed,
  },
  health: HealthState(lostHp: lostHp, hpRegenTicksRemaining: 100000),
  equipment: Equipment(
    foodSlots: const [null, null, null],
    selectedFoodSlot: 0,
    gearSlots: {EquipmentSlot.ring: ring, ...extraGear},
    summonCounts: summonCounts,
  ),
  slayerTask: onTask
      ? SlayerTask(
          categoryId: const MelvorId('melvorF:Easy'),
          monsterId: monster.id.localId,
          killsRequired: 100,
          killsCompleted: 0,
        )
      : null,
).startAction(monster, random: Random(0));

GlobalState _run(GlobalState state, int ticks) {
  final builder = StateUpdateBuilder(state);
  consumeTicks(builder, ticks, random: Random(1));
  return builder.build();
}

int _hits(GlobalState state) =>
    state.statistics.generalStat(GeneralStat.attacksHit);

/// [state] with effect [effectId] on [to], applied by its opponent, as the
/// engine applies it to a 1000 HP target.
GlobalState _withEffect(GlobalState state, String effectId, CombatSide to) {
  final battle =
      EffectBattle(
        registry: testRegistries.combatEffects,
        random: Random(0),
        state: CombatEffectsState.none,
        player: _NullView(),
        monster: _NullView(),
        playerHp: 1000,
        monsterHp: 1000,
        numberMultiplier: 10,
      )..applyEffect(
        testRegistries.combatEffects.effect(MelvorId(effectId)),
        to: to,
        by: to.opponent,
      );
  final activity = state.activeActivity! as CombatActivity;
  return state.copyWith(
    activeActivity: activity.copyWith(
      progress: activity.progress.copyWith(effects: battle.state),
    ),
  );
}

void main() {
  setUpAll(loadTestRegistries);

  group('Player.onHit', () {
    test('healingOnHitBasedOnTargetResistance heals value x 10 x the '
        "target's gear resistance / 100 on each attack's first hit", () {
      final monster = _monster(resistance: 20);
      final ring = _ring({
        'healingOnHitBasedOnTargetResistance': const [
          ModifierEntry(
            value: 10,
            scope: ModifierScope(damageTypeId: MelvorId('melvorD:Normal')),
          ),
        ],
      });
      final after = _run(_fighter(monster, ring, lostHp: 500), 95);
      final hits = _hits(after);
      expect(hits, greaterThan(0));
      // 10 * 10 * 20 / 100 = 20 hit points a hit.
      expect(500 - after.health.lostHp, 20 * hits);
    });

    test('flatCurrencyGainOnHitOnSlayerTask pays per point of the '
        "target's resistance, only on a slayer task", () {
      final monster = _monster(resistance: 20);
      final ring = _ring({
        'flatCurrencyGainOnHitOnSlayerTask': const [
          ModifierEntry(
            value: 1,
            scope: ModifierScope(
              currencyId: MelvorId('melvorD:SlayerCoins'),
              damageTypeId: MelvorId('melvorD:Normal'),
            ),
          ),
        ],
      });
      final onTask = _run(_fighter(monster, ring, onTask: true), 95);
      expect(_hits(onTask), greaterThan(0));
      expect(onTask.currency(Currency.slayerCoins), 20 * _hits(onTask));

      final offTask = _run(_fighter(monster, ring), 95);
      expect(_hits(offTask), greaterThan(0));
      expect(offTask.currency(Currency.slayerCoins), 0);
    });

    test('flatCurrencyGainOnEnemyHitBasedOnCombatLevel pays per monster '
        'combat level', () {
      final monster = _monster();
      final ring = _ring({
        'flatCurrencyGainOnEnemyHitBasedOnCombatLevel': const [
          ModifierEntry(
            value: 1,
            scope: ModifierScope(currencyId: MelvorId('melvorD:GP')),
          ),
        ],
      });
      final after = _run(_fighter(monster, ring), 95);
      expect(_hits(after), greaterThan(0));
      expect(after.currency(Currency.gp), monster.combatLevel * _hits(after));
    });

    test('flatCurrencyGainOnEnemyHit pays any currency, with the combat '
        'currency modifiers (CombatManager.addCurrency)', () {
      final monster = _monster();
      final ring = _ring({
        'flatCurrencyGainOnEnemyHit': const [
          ModifierEntry(
            value: 10,
            scope: ModifierScope(currencyId: MelvorId('melvorD:SlayerCoins')),
          ),
        ],
        'currencyGainFromCombat': const [ModifierEntry(value: 50)],
      });
      final after = _run(_fighter(monster, ring), 95);
      expect(_hits(after), greaterThan(0));
      expect(after.currency(Currency.slayerCoins), 15 * _hits(after));
    });
  });

  test('currencyGainBasedOnSummonDamage pays value / 100 of the displayed '
      'familiar damage (Player.rewardCurrencyForSummonDamage)', () {
    final monster = _monster();
    // 1000 is 1000% of the displayed damage, so one GP per hit point; the
    // player can't attack, so all damage dealt is the familiar's.
    final ring = _ring({
      'currencyGainBasedOnSummonDamage': const [
        ModifierEntry(
          value: 1000,
          scope: ModifierScope(currencyId: MelvorId('melvorD:GP')),
        ),
      ],
      'cantAttack': const [ModifierEntry(value: 1)],
    });
    final wolf = testItems.byId(
      const MelvorId('melvorF:Summoning_Familiar_Wolf'),
    );
    final after = _run(
      _fighter(
        monster,
        ring,
        extraGear: {EquipmentSlot.summon1: wolf},
        summonCounts: {EquipmentSlot.summon1: 100},
      ),
      200,
    );
    final damage = after.statistics.generalStat(GeneralStat.damageDealt);
    expect(damage, greaterThan(0));
    expect(after.currency(Currency.gp), damage);
  });

  group('damageTakenAddedAsPrayerPoints', () {
    test('rounds down each instance', () {
      // floor(damage * (value / 10) / 100): Holy Bulwark's 10 is 1%.
      expect(
        CombatCalculator.prayerPointsForDamageTaken(
          250,
          10,
          numberMultiplier: 10,
        ),
        2,
      );
      expect(
        CombatCalculator.prayerPointsForDamageTaken(
          99,
          10,
          numberMultiplier: 10,
        ),
        0,
      );
      expect(
        CombatCalculator.prayerPointsForDamageTaken(
          250,
          0,
          numberMultiplier: 10,
        ),
        0,
      );
    });

    test("pays for the monster's hits", () {
      final monster = _monster(attacks: true);
      // 1000 is 100%: a prayer point per hit point taken.
      final ring = _ring({
        'damageTakenAddedAsPrayerPoints': const [ModifierEntry(value: 1000)],
        'cantAttack': const [ModifierEntry(value: 1)],
      });
      final after = _run(_fighter(monster, ring), 200);
      final taken = after.statistics.generalStat(GeneralStat.damageTaken);
      expect(taken, greaterThan(0));
      expect(after.prayerPoints, taken);
    });

    test('pays for effect damage, each proc', () {
      final monster = _monster();
      final ring = _ring({
        'damageTakenAddedAsPrayerPoints': const [ModifierEntry(value: 1000)],
        'cantAttack': const [ModifierEntry(value: 1)],
      });
      // Past the spawn, so the fight is under way.
      final burning = _withEffect(
        _run(_fighter(monster, ring), 40),
        'melvorD:Burn',
        CombatSide.player,
      );
      final hp = burning.playerHp;
      final after = _run(burning, 9);
      final lost = hp - after.playerHp;
      expect(lost, greaterThan(0));
      expect(after.prayerPoints, lost);
    });
  });

  // The DamageCharacter behavior (combatEffects.js): the player's
  // Poison and Deadly Poison pay value / 100 of the displayed damage.
  test('currencyGainPerPoisonDamage pays for poison the player deals', () {
    final monster = _monster();
    final ring = _ring({
      'currencyGainPerPoisonDamage': const [
        ModifierEntry(
          value: 1000,
          scope: ModifierScope(currencyId: MelvorId('melvorD:SlayerCoins')),
        ),
      ],
      'cantAttack': const [ModifierEntry(value: 1)],
    });
    for (final poison in ['melvorD:Poison', 'melvorD:DeadlyPoison']) {
      final poisoned = _withEffect(
        _run(_fighter(monster, ring), 40),
        poison,
        CombatSide.monster,
      );
      final hp =
          (poisoned.activeActivity! as CombatActivity).progress.monsterHp;
      final after = _run(poisoned, 60);
      final dealt =
          hp - (after.activeActivity! as CombatActivity).progress.monsterHp;
      expect(dealt, greaterThan(0), reason: poison);
      // 1000 is 1000%: a slayer coin per hit point.
      expect(after.currency(Currency.slayerCoins), dealt, reason: poison);
    }

    // Burn pays nothing.
    final burning = _withEffect(
      _run(_fighter(monster, ring), 40),
      'melvorD:Burn',
      CombatSide.monster,
    );
    expect(_run(burning, 9).currency(Currency.slayerCoins), 0);
  });

  test('the effect engine reports each instance of damage', () {
    final damage = <(CombatSide, int)>[];
    EffectBattle(
        registry: testRegistries.combatEffects,
        random: Random(0),
        state: CombatEffectsState.none,
        player: _NullView(),
        monster: _NullView(),
        playerHp: 1000,
        monsterHp: 1000,
        onDamage: (event) => damage.add((event.holder, event.amount)),
        numberMultiplier: 10,
      )
      ..applyEffect(
        testRegistries.combatEffects.effect(const MelvorId('melvorD:Burn')),
        to: CombatSide.player,
        by: CombatSide.monster,
      )
      ..advanceTimers(3)
      ..advanceTimers(3);
    // Burn: 15% of 1000 over ten procs.
    expect(damage, [(CombatSide.player, 15), (CombatSide.player, 15)]);
  });
}

class _NullView implements CombatantView {
  @override
  int get maxHitpoints => 1000;
  @override
  bool get isBoss => false;
  @override
  bool get isImmuneToOpponent => false;
  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) => 0;
  @override
  num stat(String name) => 0;
  @override
  num level(String skill) => 1;
  @override
  num abyssalLevel(String skill) => 0;
  @override
  num get resistance => 0;
  @override
  num applyDamageModifiers(num damage) => damage;
}
