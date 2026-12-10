import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A combatant with fixed stats for effect battles.
class _View implements CombatantView {
  @override
  int get maxHitpoints => 1000;

  @override
  bool get isBoss => false;

  @override
  bool get isImmuneToOpponent => false;

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) => 0;

  @override
  num stat(String name) => switch (name) {
    'maxHitpoints' => 1000,
    'maxBarrier' => 400,
    _ => 0,
  };

  @override
  num level(String skill) => 50;

  @override
  num abyssalLevel(String skill) => 0;

  @override
  num get resistance => 0;

  @override
  num applyDamageModifiers(num damage) => damage;
}

/// A random whose rolls always pass (chance checks compare below 100).
class _AlwaysRandom implements Random {
  final Random _ints = Random(1);

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => _ints.nextInt(max);

  @override
  bool nextBool() => _ints.nextBool();
}

/// Registries with Atlas of Discovery, whose monsters have barriers.
late Registries aod;

void main() {
  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  const player = CombatSide.player;
  const monster = CombatSide.monster;

  Item item(String id) => aod.items.byId(MelvorId(id));
  CombatAction blindWarrior() =>
      aod.combat.monsterById(const MelvorId('melvorAoD:BlindWarrior'));

  group('barrier data', () {
    test('monsters carry their barrier percent', () {
      final warrior = blindWarrior();
      expect(warrior.barrierPercent, 50);
      expect(warrior.hasBarrier, isTrue);
      expect(aod.combatAction('Plant').hasBarrier, isFalse);
    });

    // Character.computeMaxBarrier: floor(maxHitpoints * percent / 100).
    test('max barrier is the percent of max hitpoints', () {
      final state = GlobalState.test(aod);
      final warrior = blindWarrior();
      expect(state.enemyMaxHitpoints(warrior), 60);
      expect(state.enemyMaxBarrier(warrior), 30);
      expect(state.enemyMaxBarrier(aod.combatAction('Plant')), 0);
    });

    // CombatManager.dropBarrierDust:
    // max(floor(Hitpoints * percent / 100 / 20), 1).
    test('Barrier Dust drop count', () {
      expect(barrierDustDrop(blindWarrior()), 1);
      final earthGolem = aod.combat.monsterById(
        const MelvorId('melvorAoD:EarthGolem'),
      );
      expect(barrierDustDrop(earthGolem), 3);
      expect(barrierDustDrop(aod.combatAction('Plant')), 0);
    });

    test('the barrier left is saved with the fight', () {
      const progress = CombatProgressState(
        monsterHp: 60,
        monsterBarrier: 12,
        playerAttackTicksRemaining: 24,
        monsterAttackTicksRemaining: 24,
      );
      final json = progress.toJson();
      expect(json['monsterBarrier'], 12);
      expect(CombatProgressState.fromJson(json).monsterBarrier, 12);
      expect(
        CombatProgressState.fromJson(
          progress.copyWith(monsterBarrier: 0).toJson(),
        ).monsterBarrier,
        0,
      );
    });
  });

  // Player.applySummonDamageModifiers.
  group('familiar damage to barrier', () {
    test('percent, then flat damage in tens', () {
      expect(
        familiarBarrierDamage(
          100,
          StubModifierProvider(),
          combatType: CombatType.melee,
          numberMultiplier: 10,
        ),
        100,
      );
      expect(
        familiarBarrierDamage(
          100,
          StubModifierProvider({
            'barrierSummonDamage': 50,
            'flatBarrierSummonDamage': 2,
            'flatBarrierSummonDamageMelee': 1,
            'flatBarrierSummonDamageRanged': 100,
          }),
          combatType: CombatType.melee,
          numberMultiplier: 10,
        ),
        // 100 * 1.5 + (2 + 1) * 10.
        180,
      );
    });
  });

  group('barrier in the effect engine', () {
    EffectBattle battle({int barrier = 30}) => EffectBattle(
      registry: aod.combatEffects,
      random: _AlwaysRandom(),
      state: CombatEffectsState.none,
      player: _View(),
      monster: _View(),
      playerHp: 1000,
      monsterHp: 1000,
      monsterBarrier: barrier,
      numberMultiplier: 10,
    );

    EffectApplicator applicator(String id, {bool bypass = false}) =>
        EffectApplicator(
          selection: SingleEffect(MelvorId(id)),
          bypassBarrier: bypass,
        );

    // Character.processEffectApplicator.
    test('effects land through a barrier only when they bypass it', () {
      final shielded = battle()
        ..processApplicator(player, applicator('melvorD:Burn'));
      expect(shielded.state.monster.effects, isEmpty);

      final bypassing = battle()
        ..processApplicator(
          player,
          applicator('melvorAoD:BarrierBurn', bypass: true),
        );
      expect(bypassing.state.monster.effects, hasLength(1));

      final broken = battle(barrier: 0)
        ..processApplicator(player, applicator('melvorD:Burn'));
      expect(broken.state.monster.effects, hasLength(1));
    });

    // Character.damage: only BarrierBleed and BarrierBurn hurt a barrier.
    test('barrier damage over time strips the barrier, not hitpoints', () {
      final burning = battle(barrier: 300)
        ..processApplicator(
          player,
          applicator('melvorAoD:BarrierBurn', bypass: true),
        )
        ..advanceTimers(100);
      expect(burning.hp(monster), 1000);
      expect(burning.barrier(monster), lessThan(300));
    });

    // The BarrierRegen passive's effect (the HealBarrier behavior): 25% of the
    // max barrier every 7 of the holder's turns, even once broken, and a
    // stack of the Barrier Regeneration Debuff.
    test('barrier regeneration', () {
      final regen = battle(barrier: 0)
        ..applyEffect(
          aod.combatEffects.effect(
            const MelvorId('melvorD:EndOfTurnMaxBarrierRegen'),
          ),
          to: monster,
          by: monster,
        );
      for (var turn = 0; turn < 6; turn++) {
        regen.raise(monster, EffectEvent.endOfTurn);
      }
      expect(regen.barrier(monster), 0);
      regen.raise(monster, EffectEvent.endOfTurn);
      expect(regen.barrier(monster), 100);
      expect(
        regen.hasEffect(monster, const MelvorId('melvorD:BarrierRegenDebuff')),
        isTrue,
      );
    });

    test('other damage over time does nothing to a barrier', () {
      final burning = battle(barrier: 300)
        ..applyEffect(
          aod.combatEffects.effect(const MelvorId('melvorD:Burn')),
          to: monster,
          by: player,
        )
        ..advanceTimers(100);
      expect(burning.hp(monster), 1000);
      expect(burning.barrier(monster), 300);
    });
  });

  group('barrier condition', () {
    final condition = ModifierCondition.fromJson(const {
      'type': 'Barrier',
      'character': 'Enemy',
      'value': 0,
      'operator': '>',
    }, namespace: 'melvorAoD');

    test('parses', () => expect(condition, isA<BarrierCondition>()));

    test('holds while the enemy barrier is up', () {
      expect(
        const ConditionContext(enemyBarrierPercent: 50).evaluate(condition),
        isTrue,
      );
      expect(
        const ConditionContext(enemyBarrierPercent: 0).evaluate(condition),
        isFalse,
      );
      // An enemy without a barrier: Melvor's percent is NaN.
      expect(ConditionContext.empty.evaluate(condition), isFalse);
    });

    test('the fight builds the percent from the barrier left', () {
      final state = GlobalState.test(aod);
      final context = state.buildCombatConditionContext(
        enemyAction: blindWarrior(),
        enemyCurrentHp: 60,
        enemyBarrier: 15,
      );
      expect(context.enemyBarrierPercent, 50);
      expect(
        state
            .buildCombatConditionContext(
              enemyAction: aod.combatAction('Plant'),
              enemyCurrentHp: 10,
            )
            .enemyBarrierPercent,
        isNull,
      );
    });
  });

  group('fighting a monster with a barrier', () {
    // Eye-conic Cave, Blind Warrior's area, opens once its point of
    // interest is discovered.
    const level99 = SkillState(xp: 13034431, masteryPoolXp: 0);
    GlobalState geared({Item? gem, Item? tablet}) => GlobalState.test(
      aod,
      skillStates: const {
        Skill.hitpoints: level99,
        Skill.attack: level99,
        Skill.strength: level99,
        Skill.defence: level99,
      },
      cartography: CartographyState(
        maps: {
          const MelvorId('melvorAoD:Melvor'): WorldMapState(
            discoveredPoints: {const MelvorId('melvorAoD:EyeConicCave')},
          ),
        },
      ),
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.gem: ?gem, EquipmentSlot.summon1: ?tablet},
        summonCounts: {if (tablet != null) EquipmentSlot.summon1: 1000},
      ),
    );

    StateUpdateBuilder fight(GlobalState state, {required int ticks}) {
      final started = state.startAction(blindWarrior(), random: Random(0));
      final builder = StateUpdateBuilder(started);
      consumeTicks(builder, ticks, random: Random(0));
      return builder;
    }

    CombatProgressState progress(StateUpdateBuilder builder) =>
        (builder.state.activeActivity! as CombatActivity).progress;

    test('the monster spawns behind a full barrier the player cannot '
        'break', () {
      final builder = fight(geared(), ticks: 600);
      final combat = progress(builder);
      expect(combat.isSpawning, isFalse);
      expect(combat.monsterBarrier, 30);
      expect(combat.monsterHp, 60);
      // Hits deal no damage, so no combat XP.
      expect(builder.state.skillState(Skill.attack).xp, level99.xp);
    });

    // Character.attack: flatBarrierDamage on the first hit of an attack.
    test('flatBarrierDamage strips the barrier', () {
      final builder = fight(
        geared(gem: item('melvorAoD:Barrier_Gem')),
        ticks: 600,
      );
      // 15 per hit landed: the barrier falls within a few hits, then the
      // player damages hitpoints.
      expect(
        builder.state.skillState(Skill.attack).xp,
        greaterThan(level99.xp),
      );
    });

    test('a familiar breaks the barrier', () {
      final builder = fight(
        geared(tablet: item('melvorF:Summoning_Familiar_Wolf')),
        ticks: 1200,
      );
      expect(
        builder.state.skillState(Skill.attack).xp,
        greaterThan(level99.xp),
      );
    });

    test('a kill drops Barrier Dust', () {
      final builder = fight(
        geared(tablet: item('melvorF:Summoning_Familiar_Wolf')),
        ticks: 3000,
      );
      final dust = builder.state.loot.stacks.where(
        (stack) => stack.item.id == barrierDustId,
      );
      expect(dust, isNotEmpty);
    });
  });
}
