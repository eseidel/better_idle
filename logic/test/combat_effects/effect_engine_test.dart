import 'dart:convert';
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart' show loadCachedRegistries;
import 'package:test/test.dart';

import '../test_helper.dart';

/// A combatant with fixed stats; modifiers are keyed by name, or by
/// `name@group` for effect-group scoped values.
class _View implements CombatantView {
  _View({
    this.maxHitpoints = 1000,
    this.modifiers = const {},
    this.resistance = 0,
    this.damageMultiplier = 1,
    this.isImmuneToOpponent = false,
  });

  @override
  final int maxHitpoints;
  final Map<String, num> modifiers;
  @override
  final num resistance;
  final num damageMultiplier;
  @override
  final bool isImmuneToOpponent;

  @override
  bool get isBoss => false;

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) {
    var total = modifiers[name] ?? 0;
    for (final group in effectGroups) {
      total += modifiers['$name@${group.toJson()}'] ?? 0;
    }
    return total;
  }

  @override
  num stat(String name) => switch (name) {
    'maxHit' => 100,
    'minHit' => 10,
    'maxHitpoints' => maxHitpoints,
    _ => 0,
  };

  @override
  num level(String skill) => 50;
  @override
  num abyssalLevel(String skill) => 0;

  @override
  num applyDamageModifiers(num damage) => damage * damageMultiplier;
}

CombatEffectRegistry get _registry => testRegistries.combatEffects;

CombatEffect _effect(String id) => _registry.effect(MelvorId(id));

/// Random whose doubles are always [value] (so a chance below
/// `value * 100` fails), with a seeded integer source.
class _FixedRandom implements Random {
  _FixedRandom(this.value);
  final double value;
  final Random _ints = Random(1);

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => _ints.nextInt(max);

  @override
  bool nextBool() => _ints.nextBool();
}

EffectBattle _battle({
  CombatEffectsState state = CombatEffectsState.none,
  _View? player,
  _View? monster,
  int playerHp = 1000,
  int monsterHp = 1000,
  double roll = 0.999,
  bool Function(CombatSide, ModifierCondition)? conditionHolds,
}) {
  return EffectBattle(
    registry: _registry,
    random: _FixedRandom(roll),
    state: state,
    player: player ?? _View(),
    monster: monster ?? _View(),
    playerHp: playerHp,
    monsterHp: monsterHp,
    conditionHolds: conditionHolds,
    numberMultiplier: 10,
  );
}

void main() {
  setUpAll(loadTestRegistries);

  const player = CombatSide.player;
  const monster = CombatSide.monster;

  group('damage over time', () {
    test('Burn deals 15% of current HP over 10 procs, 250ms apart', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Burn'), to: monster, by: player);
      final burn = battle.state.monster.effects.single;
      // max(floor(150 / 10), 1) per proc; 250ms rounds to 3 ticks.
      expect(burn.parameters['damagePerProc'], 15);
      expect(burn.timers, {'proc': 3});
      expect(battle.state.ticksUntilNextTimer, 3);

      battle.advanceTimers(3);
      expect(battle.hp(monster), 985);
      expect(battle.state.monster.effects.single.parameters['procs'], 9);

      for (var i = 0; i < 9; i++) {
        battle.advanceTimers(3);
      }
      // All ten procs land, including the one that removes the burn.
      expect(battle.hp(monster), 850);
      expect(battle.state.monster.isEmpty, isTrue);
      expect(battle.modifiersChanged(monster), isTrue);
    });

    test('DoT damage uses damage modifiers, resistance and the cap', () {
      final battle = _battle(
        player: _View(damageMultiplier: 2),
        monster: _View(
          maxHitpoints: 100000,
          resistance: 50,
          modifiers: {'burnDOTDamageTaken': 100},
        ),
        monsterHp: 100000,
      )..applyEffect(_effect('melvorD:Burn'), to: monster, by: player);
      // 15% of 100000 = 15000, x2 damage modifiers, x2 burn damage taken,
      // capped at 1000 x 10, then halved by resistance.
      final burn = battle.state.monster.effects.single;
      expect(burn.parameters['damagePerProc'], 500);
    });

    test('ablazeDOTDamageTakenIfCorrupted counts only while corrupted '
        '(Character.getDotDamageModifier)', () async {
      final abyss = await loadCachedRegistries(
        expansions: {Expansion.intoTheAbyss},
      );
      int ablazePerProc({required bool corrupted}) {
        final battle =
            EffectBattle(
              registry: abyss.combatEffects,
              random: _FixedRandom(0.999),
              numberMultiplier: 10,
              state: corrupted
                  ? const CombatEffectsState(
                      monster: CombatantEffects([
                        ActiveEffect(
                          effectId: MelvorId('melvorItA:Corruption0'),
                          source: CombatSide.monster,
                        ),
                      ]),
                    )
                  : CombatEffectsState.none,
              player: _View(),
              monster: _View(
                maxHitpoints: 100000,
                modifiers: {'ablazeDOTDamageTakenIfCorrupted': 100},
              ),
              playerHp: 1000,
              monsterHp: 100000,
            )..applyEffect(
              abyss.combatEffects.effect(const MelvorId('melvorItA:Ablaze')),
              to: monster,
              by: player,
            );
        final ablaze = battle.state.monster.effects.singleWhere(
          (e) => e.effectId == const MelvorId('melvorItA:Ablaze'),
        );
        return ablaze.parameters['damagePerProc']!.toInt();
      }

      final plain = ablazePerProc(corrupted: false);
      expect(plain, greaterThan(0));
      expect(ablazePerProc(corrupted: true), 2 * plain);
    });

    test('DoT lifesteal heals the effect source', () {
      final battle =
          _battle(
              player: _View(modifiers: {'burnLifesteal': 50}),
              playerHp: 500,
            )
            ..applyEffect(_effect('melvorD:Burn'), to: monster, by: player)
            ..advanceTimers(3);
      // 50% of the 15 damage.
      expect(battle.hp(player), 507);
    });

    test('a mid-burn state survives a JSON round trip', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Burn'), to: monster, by: player)
        ..advanceTimers(3);
      final json = jsonEncode(battle.state.toJson());
      final restored = CombatEffectsState.maybeFromJson(jsonDecode(json));
      expect(restored, battle.state);

      final resumed = _battle(state: restored, monsterHp: battle.hp(monster))
        ..advanceTimers(3);
      expect(resumed.hp(monster), 970);
      expect(resumed.state.monster.effects.single.parameters['procs'], 8);
    });

    test('Frostburn damages the holder at the end of its own turns', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Frostburn'), to: monster, by: player)
        ..raise(monster, EffectEvent.endOfTurn);
      // 3% of current HP.
      expect(battle.hp(monster), 970);
      final contributions = EffectContributions.of(
        battle.state.monster,
        _registry,
      );
      expect(contributions.modifier('attackInterval'), 10);
    });

    test('Regen heals over time', () {
      final regen = _registry.effects.firstWhere(
        (e) => e.id.localId == 'Heal0',
      );
      final battle = _battle(playerHp: 100)
        ..applyEffect(regen, to: player, by: player);
      expect(battle.state.player.effects.single.timers, isNotEmpty);
      battle.advanceTimers(battle.state.ticksUntilNextTimer!);
      expect(battle.hp(player), greaterThan(100));
    });
  });

  group('crowd control', () {
    test('Stun interrupts, debuffs, and grants stun immunity', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Stun'), to: monster, by: player);
      expect(battle.wasInterrupted(monster), isTrue);
      expect(battle.wasInterrupted(player), isFalse);
      final contributions = EffectContributions.of(
        battle.state.monster,
        _registry,
      );
      expect(contributions.modifier('cantAttack'), 1);
      expect(contributions.modifier('damageTaken'), 30);
      expect(contributions.groups, contains(EffectGroupIds.stunLike));
      expect(battle.state.monster.effects.map((e) => e.effectId.localId), [
        'Stun',
        'StunImmunity',
      ]);

      // One monster turn wears off a 1-turn stun.
      battle.raise(monster, EffectEvent.endOfTurn);
      expect(battle.state.monster.effects.map((e) => e.effectId.localId), [
        'StunImmunity',
      ]);
      expect(
        battle
            .state
            .monster[const MelvorId('melvorD:StunImmunity')]!
            .parameters['turns'],
        2,
      );

      // Stun immunity blocks the next stun.
      battle.applyEffect(_effect('melvorD:Stun'), to: monster, by: player);
      expect(battle.state.monster.effects, hasLength(1));
    });

    test("the opponent's turns do not count down a self-counting effect", () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Stun'), to: monster, by: player)
        ..raise(player, EffectEvent.endOfTurn);
      expect(battle.state.monster[const MelvorId('melvorD:Stun')], isNotNull);
    });

    test('Sleep leaves Drowsy behind when it ends', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Sleep'), to: player, by: monster)
        ..raise(player, EffectEvent.endOfTurn);
      expect(battle.state.player.effects.map((e) => e.effectId.localId), [
        'Drowsy',
      ]);
    });

    test('the stun duration modifier on the source adds a turn', () {
      final battle = _battle(
        player: _View(modifiers: {'stunDurationIncreaseChance': 100}),
        roll: 0,
      )..applyEffect(_effect('melvorD:Stun'), to: monster, by: player);
      expect(
        battle
            .state
            .monster[const MelvorId('melvorD:Stun')]!
            .parameters['turns'],
        2,
      );
    });
  });

  group('immunity', () {
    test('effectImmunity for a group blocks the effect', () {
      final battle = _battle(
        monster: _View(modifiers: {'effectImmunity@melvorD:StunLike': 1}),
      )..applyEffect(_effect('melvorD:Stun'), to: monster, by: player);
      expect(battle.state.monster.isEmpty, isTrue);
      expect(battle.wasInterrupted(monster), isFalse);
    });

    test('effectIgnoreChance rolls to ignore', () {
      final burn = _effect('melvorD:Burn');
      final ignored = _battle(
        monster: _View(modifiers: {'effectIgnoreChance@melvorD:BurnDOT': 50}),
        roll: 0.1,
      )..applyEffect(burn, to: monster, by: player);
      expect(ignored.state.monster.isEmpty, isTrue);
      final landed = _battle(
        monster: _View(modifiers: {'effectIgnoreChance@melvorD:BurnDOT': 50}),
        roll: 0.9,
      )..applyEffect(burn, to: monster, by: player);
      expect(landed.state.monster.isEmpty, isFalse);
    });

    test('an opponent immune to the source blocks applicators', () {
      final battle = _battle(monster: _View(isImmuneToOpponent: true))
        ..processApplicator(
          player,
          const EffectApplicator(
            selection: SingleEffect(MelvorId('melvorD:Burn')),
          ),
        );
      expect(battle.state.monster.isEmpty, isTrue);
    });

    test('an exclusive group already active blocks the effect', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Burn'), to: monster, by: player);
      final before = battle.state;
      // Burn is exclusive with BurnDOT: reapplying fires EffectReapplied
      // instead, which Burn ignores.
      battle.applyEffect(_effect('melvorD:Burn'), to: monster, by: player);
      expect(battle.state, before);
    });
  });

  group('stacking and modifiers', () {
    test('a stacking debuff grows on reapply up to its max', () {
      final effect = _effect('melvorD:DecreasedEvasionStacking');
      final battle = _battle();
      for (var i = 0; i < 5; i++) {
        battle.applyEffect(effect, to: monster, by: player);
      }
      final contributions = EffectContributions.of(
        battle.state.monster,
        _registry,
      );
      expect(contributions.modifier('evasion'), -30);
    });

    test('a combo builds on hits and drops on a miss', () {
      final combo = _registry.effects.firstWhere(
        (e) => e.id.localId == 'Flurry0',
      );
      final battle = _battle()
        ..applyEffect(combo, to: player, by: player)
        ..raise(player, EffectEvent.hitWithAttack)
        ..raise(player, EffectEvent.hitWithAttack);
      expect(battle.state.player.effects.single.statGroups['stacks'], 2);
      battle.raise(player, EffectEvent.missedWithAttack);
      expect(battle.state.player.isEmpty, isTrue);
    });

    test('contributions are memoized per effects instance', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Stun'), to: monster, by: player);
      final effects = battle.state.monster;
      expect(
        identical(
          EffectContributions.of(effects, _registry),
          EffectContributions.of(effects, _registry),
        ),
        isTrue,
      );
      expect(
        EffectContributions.of(CombatantEffects.none, _registry),
        EffectContributions.none,
      );
      expect(EffectContributions.none.isEmpty, isTrue);
    });

    test('an untouched battle returns the original state instance', () {
      final start = _battle()
        ..applyEffect(_effect('melvorD:Stun'), to: monster, by: player);
      final state = start.state;
      final battle = _battle(state: state)
        ..raise(player, EffectEvent.hitWithAttack);
      expect(identical(battle.state, state), isTrue);
    });
  });

  group('lifecycle', () {
    test('EndOfFight removes fight-long effects on both sides', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Stun'), to: monster, by: player)
        ..applyEffect(_effect('melvorD:Burn'), to: player, by: monster)
        ..endFight();
      // Burn has no EndOfFight trigger; it is dropped with the monster
      // instead.
      expect(battle.state.monster.isEmpty, isTrue);
      expect(battle.state.player.isEmpty, isFalse);
      battle.removeAll(player);
      expect(battle.state.isEmpty, isTrue);
    });

    test('equipment changes remove effects tied to an item', () {
      final shield = _effect('melvorF:Absorbing_Shield');
      final battle = _battle()
        ..applyEffect(shield, to: player, by: player)
        ..equipmentChanged(
          (item) => item == const MelvorId('melvorF:Absorbing_Shield'),
        );
      expect(battle.state.player.isEmpty, isFalse);
      battle.equipmentChanged((_) => false);
      expect(battle.state.player.isEmpty, isTrue);
    });

    test('removeEffect and parameterOf', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Burn'), to: monster, by: player);
      const burn = MelvorId('melvorD:Burn');
      expect(battle.parameterOf(monster, burn, 'procs'), 10);
      battle.removeEffect(monster, burn);
      expect(battle.parameterOf(monster, burn, 'procs'), isNull);
      battle.removeEffect(monster, burn);
    });
  });

  group('applicators', () {
    test('chance and condition gate the application', () {
      const burn = EffectApplicator(
        selection: SingleEffect(MelvorId('melvorD:Burn')),
        chance: 50,
      );
      final missed = _battle(roll: 0.6)..processApplicator(player, burn);
      expect(missed.state.monster.isEmpty, isTrue);
      final hit = _battle(roll: 0.4)..processApplicator(player, burn);
      expect(hit.state.monster.isEmpty, isFalse);
      // A doubled chance always lands.
      final doubled = _battle(roll: 0.9)
        ..processApplicators(player, [burn], chanceMultiplier: 2);
      expect(doubled.state.monster.isEmpty, isFalse);

      const conditional = EffectApplicator(
        selection: SingleEffect(MelvorId('melvorD:Burn')),
        condition: ModifierApplicatorCondition(FightingSlayerTaskCondition()),
      );
      final unmet = _battle(roll: 0)..processApplicator(player, conditional);
      expect(unmet.state.monster.isEmpty, isTrue);
      final met = _battle(conditionHolds: (_, _) => true)
        ..processApplicator(player, conditional);
      expect(met.state.monster.isEmpty, isFalse);

      // The condition is asked of the applicator's holder.
      final holders = <CombatSide>[];
      _battle(
          conditionHolds: (holder, _) {
            holders.add(holder);
            return false;
          },
        )
        ..processApplicator(player, conditional)
        ..processApplicator(monster, conditional);
      expect(holders, [player, monster]);
    });

    // Character.checkEffectApplicatorCondition: DamageDealt and DamageTaken
    // compare the triggering hit's damage, the threshold read from the
    // applying character.
    test('hit damage conditions compare the triggering hit', () {
      final stun = EffectApplicator(
        selection: const SingleEffect(MelvorId('melvorD:Stun')),
        condition: ApplicatorCondition.fromJson(const {
          'type': 'DamageTaken',
          'operator': '>',
          'rhValue': 'self.stats.maxHitpoints * 0.3',
        }, namespace: 'melvorD'),
      );
      EffectSource taken(num damage) =>
          (kind: EffectSourceKind.other, damageDealt: 0, damageTaken: damage);
      // The player (1000 max HP) stuns only on hits above 300.
      final small = _battle(roll: 0)
        ..processApplicator(player, stun, source: taken(300));
      expect(small.state.monster.isEmpty, isTrue);
      final big = _battle(roll: 0)
        ..processApplicator(player, stun, source: taken(301));
      expect(big.state.monster.isEmpty, isFalse);
      // `self` is the applying character: a 2000 HP player needs more.
      final tough = _battle(roll: 0, player: _View(maxHitpoints: 2000))
        ..processApplicator(player, stun, source: taken(301));
      expect(tough.state.monster.isEmpty, isTrue);
      // An applicator fired by no hit reads 0 damage.
      final none = _battle(roll: 0)..processApplicator(player, stun);
      expect(none.state.monster.isEmpty, isTrue);
    });

    test('Every, Some and value conditions combine', () {
      ApplicatorCondition parse(Map<String, dynamic> json) =>
          ApplicatorCondition.fromJson(json, namespace: 'melvorD');
      bool lands(
        ApplicatorCondition condition, {
        bool modifierHolds = true,
        _View? view,
        num damageDealt = 100,
      }) {
        final battle =
            _battle(
              roll: 0,
              player: view,
              conditionHolds: (_, _) => modifierHolds,
            )..processApplicator(
              player,
              EffectApplicator(
                selection: const SingleEffect(MelvorId('melvorD:Burn')),
                condition: condition,
              ),
              source: (
                kind: EffectSourceKind.attack,
                damageDealt: damageDealt,
                damageTaken: 0,
              ),
            );
        return !battle.state.monster.isEmpty;
      }

      const dealtOver50 = {
        'type': 'DamageDealt',
        'operator': '>=',
        'rhValue': 50,
      };
      const slayer = {'type': 'FightingSlayerTask'};
      final every = parse(const {
        'type': 'Every',
        'conditions': [dealtOver50, slayer],
      });
      expect(every, isA<AllApplicatorConditions>());
      expect(lands(every), isTrue);
      expect(lands(every, modifierHolds: false), isFalse);
      expect(lands(every, damageDealt: 49), isFalse);
      final some = parse(const {
        'type': 'Some',
        'conditions': [dealtOver50, slayer],
      });
      expect(lands(some, modifierHolds: false), isTrue);
      expect(lands(some, modifierHolds: false, damageDealt: 49), isFalse);

      // Maim (Atlas of Discovery): slows only with onHitSlowMagnitude.
      final value = parse(const {
        'type': 'CharacterValue',
        'lhValue': 'self.modifier.onHitSlowMagnitude',
        'operator': '>',
        'rhValue': 0,
      });
      expect(lands(value), isFalse);
      expect(
        lands(value, view: _View(modifiers: const {'onHitSlowMagnitude': 5})),
        isTrue,
      );
    });

    test('a table roll applies one of its rows', () {
      final battle = _battle()
        ..processApplicator(
          player,
          const EffectApplicator(
            selection: EffectTableRoll(MelvorId('melvorF:ElementalEffect')),
          ),
        );
      final applied = battle.state.monster.effects.single.effectId;
      expect(['Freeze', 'Burn', 'Frostburn'], contains(applied.localId));
    });

    test('self-targeted effects land on the applier', () {
      final battle = _battle()
        ..processApplicator(
          monster,
          const EffectApplicator(
            selection: SingleEffect(
              MelvorId('melvorD:EndOfTurnCurrentHealing'),
              initialParams: {'XTurns': 1, 'percent': 10},
            ),
            appliesWhen: ApplicatorTrigger.startOfFight,
          ),
        );
      expect(battle.state.monster.effects, hasLength(1));
    });
  });

  test('rollDamage sums fixed and rolled terms', () {
    final battle = _battle(roll: 0.5);
    final total = battle.rollDamage(const [
      DamageRoll(
        character: DamageRollCharacter.attacker,
        maxRoll: DamageRollType.fixed,
        maxPercent: 5,
        roll: false,
      ),
      DamageRoll(
        character: DamageRollCharacter.target,
        maxRoll: DamageRollType.maxHP,
        maxPercent: 10,
        roll: false,
      ),
    ], attacker: player);
    expect(total, 50 + 100);
    final rolled = battle.rollDamage(const [
      DamageRoll(
        character: DamageRollCharacter.attacker,
        maxRoll: DamageRollType.maxHit,
        maxPercent: 100,
        minRoll: DamageRollType.minHit,
        minPercent: 100,
        roll: true,
      ),
    ], attacker: player);
    expect(rolled, inInclusiveRange(10, 100));
  });

  group('damage roll types (attacks.js getDamageRoll)', () {
    num value(
      EffectBattle battle,
      DamageRollType type,
      num percent, {
      num damageDealt = 0,
    }) => battle.rollDamage(
      [
        DamageRoll(
          character: DamageRollCharacter.attacker,
          maxRoll: type,
          maxPercent: percent,
          roll: false,
        ),
      ],
      attacker: player,
      damageDealt: damageDealt,
    );

    test('scaled values are floored', () {
      final battle = _battle(playerHp: 333);
      // floor(333 * 10 / 100).
      expect(value(battle, DamageRollType.currentHP, 10), 33);
      // _View: maxHit 100, minHit 10, every level 50.
      expect(value(battle, DamageRollType.maxHit, 15), 15);
      expect(value(battle, DamageRollType.baseMaxHP, 100), 500);
      expect(value(battle, DamageRollType.magicScaling, 100), 510);
      expect(value(battle, DamageRollType.reflection, 100), 1500);
      expect(value(battle, DamageRollType.defenceLevel, 100), 500);
    });

    test('fixed amounts are ten times the percent', () {
      final battle = _battle();
      expect(value(battle, DamageRollType.fixed, 6), 60);
      expect(value(battle, DamageRollType.one, 50), 1);
      // 10 * 20 + maxHit / 2.
      expect(value(battle, DamageRollType.fixedPlusMaxHit50, 20), 250);
    });

    test("conditional types read the target's effects", () {
      final battle = _battle();
      expect(value(battle, DamageRollType.poisonFixed100, 10), 100);
      expect(value(battle, DamageRollType.poisonMax35, 100), 100);
      expect(value(battle, DamageRollType.poisonedMaxHit, 100), 0);
      expect(value(battle, DamageRollType.burnMaxHit100, 100), 100);
      battle
        ..applyEffect(_effect('melvorD:Poison'), to: monster, by: player)
        ..applyEffect(_effect('melvorD:Burn'), to: monster, by: player);
      expect(value(battle, DamageRollType.poisonFixed100, 10), 200);
      expect(value(battle, DamageRollType.poisonMax35, 100), 135);
      expect(value(battle, DamageRollType.poisonMin35, 100), 13);
      expect(value(battle, DamageRollType.poisonedMaxHit, 100), 100);
      expect(value(battle, DamageRollType.burnFixed100, 10), 200);
      expect(value(battle, DamageRollType.burnMaxHit100, 100), 200);
    });

    test("HP-scaled types read the attacker's hitpoints", () {
      final battle = _battle(playerHp: 500);
      // maxHit 100 at 50% HP.
      expect(value(battle, DamageRollType.maxHitScaledByHP, 100), 50);
      expect(value(battle, DamageRollType.maxHitScaledByHP2x, 100), 100);
      expect(value(battle, DamageRollType.hpUnder90, 5), 50);
      expect(value(_battle(), DamageRollType.hpUnder90, 5), 0);
    });

    test('Rend deals 250% of damage dealt once the target is hurt', () {
      expect(value(_battle(), DamageRollType.rend, 100, damageDealt: 40), 40);
      expect(
        value(
          _battle(monsterHp: 900),
          DamageRollType.rend,
          100,
          damageDealt: 40,
        ),
        100,
      );
    });

    test("MaxHitDR adds the attacker's resistance to the percent", () {
      final battle = _battle(player: _View(resistance: 20));
      expect(value(battle, DamageRollType.maxHitDR, 100), 120);
    });
  });

  group('CombatEffectsState', () {
    test('elapse moves timers without firing them', () {
      final battle = _battle()
        ..applyEffect(_effect('melvorD:Burn'), to: monster, by: player);
      final state = battle.state.elapse(2);
      expect(state.ticksUntilNextTimer, 1);
      expect(state.elapse(0), state);
      expect(CombatEffectsState.none.elapse(5), CombatEffectsState.none);
    });

    test('empty state serializes to null', () {
      expect(CombatEffectsState.none.toJson(), isNull);
      expect(CombatEffectsState.maybeFromJson(null), CombatEffectsState.none);
      expect(CombatSide.player.opponent, CombatSide.monster);
      expect(
        CombatEffectsState.none
            .withSide(
              monster,
              const CombatantEffects([
                ActiveEffect(
                  effectId: MelvorId('melvorD:Burn'),
                  source: player,
                ),
              ]),
            )[monster]
            .effects,
        hasLength(1),
      );
    });

    test('ActiveEffect JSON keeps source, damage and values', () {
      const effect = ActiveEffect(
        effectId: MelvorId('melvorD:Bleed100'),
        source: CombatSide.monster,
        sourceKind: EffectSourceKind.attack,
        damageDealt: 40,
        damageTaken: 3,
        parameters: {'procs': 4},
        statGroups: {'stacks': 2},
        timers: {'proc': 5},
      );
      final restored = ActiveEffect.fromJson(
        jsonDecode(jsonEncode(effect.toJson())) as Map<String, dynamic>,
      );
      expect(restored, effect);
      expect(restored.hashCode, effect.hashCode);
      expect(restored.toString(), contains('Bleed100'));
      expect(effectIntervalTicks(50), 1);
      expect(effectIntervalTicks(2500), 25);
    });
  });
}
