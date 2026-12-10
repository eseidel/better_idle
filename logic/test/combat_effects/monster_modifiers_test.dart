import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

CombatEffectRegistry get _effects => testRegistries.combatEffects;

CombatPassive _passive(String id) => _effects.passive(MelvorId(id));

/// A passive with just [modifiers].
CombatPassive _with(Map<String, Object> modifiers) => CombatPassive(
  id: const MelvorId('test:Passive'),
  name: 'Test',
  modifiers: ModifierDataSet.fromJson(modifiers, namespace: 'melvorD'),
);

/// An unavoidable 10-damage attack.
const _jab = SpecialAttack(
  id: MelvorId('test:Jab'),
  name: 'Jab',
  damage: [
    DamageRoll(
      character: DamageRollCharacter.attacker,
      maxRoll: DamageRollType.fixed,
      maxPercent: 1,
      roll: false,
    ),
  ],
  cantMiss: true,
);

CombatAction _monster({
  List<CombatPassive> passives = const [],
  AttackType attackType = AttackType.melee,
  bool jabs = false,
}) => CombatAction(
  id: ActionId.test(Skill.combat, 'Brute'),
  name: 'Brute',
  levels: const MonsterLevels(
    hitpoints: 100,
    attack: 1,
    strength: 1,
    defense: 1,
    ranged: 1,
    magic: 1,
  ),
  attackType: attackType,
  attackSpeed: 2.4,
  lootChance: 0,
  minGpDrop: 0,
  maxGpDrop: 0,
  passives: passives,
  attacks: jabs ? AttackSelection(const [(attack: _jab, chance: 100)]) : null,
);

const Map<Skill, SkillState> _sturdy = {
  Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
  Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
  Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
};

GlobalState _fighting(
  CombatAction monster, {
  int monsterHp = 1000,
  int playerTicks = 1000,
  int monsterTicks = 1000,
  int? spawnTicks,
}) => GlobalState.test(
  Registries.test(
    actions: [monster],
    combat: CombatRegistry.test([monster]),
    combatEffects: CombatEffectRegistry(
      effects: _effects.effects.toList(),
      groups: _effects.groups.toList(),
      tables: _effects.tables.toList(),
      passives: _effects.passives.toList(),
      attacks: [..._effects.attacks, _jab],
    ),
  ),
  skillStates: _sturdy,
  activeActivity: CombatActivity(
    context: MonsterCombatContext(monsterId: monster.id.localId),
    progress: CombatProgressState(
      monsterHp: monsterHp,
      playerAttackTicksRemaining: playerTicks,
      monsterAttackTicksRemaining: monsterTicks,
      spawnTicksRemaining: spawnTicks,
    ),
    progressTicks: 0,
    totalTicks: 24,
  ),
);

/// Random whose doubles are always [value], with seeded integers.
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

int _monsterHp(StateUpdateBuilder builder) =>
    (builder.state.activeActivity! as CombatActivity).progress.monsterHp;

void main() {
  setUpAll(loadTestRegistries);

  group('max hitpoints (Character.modifyMaxHP)', () {
    test('passives scale and add to max HP', () {
      MonsterCombatStats stats(List<CombatPassive> passives) =>
          MonsterCombatStats.fromAction(
            _monster(passives: passives),
            numberMultiplier: 10,
          );
      expect(stats(const []).maxHitpoints, 1000);
      expect(stats([_passive('melvorD:BigBoi')]).maxHitpoints, 1500);
      expect(stats([_passive('melvorF:EventPassive2')]).maxHitpoints, 3000);
      // floor(1000 * (1 - 0.9)) is 99 in floating point, in Melvor too.
      expect(stats([_passive('melvorD:AbsoluteThickness')]).maxHitpoints, 99);
    });

    test('the monster spawns at its modified max HP', () {
      final monster = _monster(passives: [_passive('melvorD:BigBoi')]);
      final builder = StateUpdateBuilder(
        _fighting(monster, monsterHp: 0, spawnTicks: 1),
      );
      consumeTicks(builder, 1, random: Random(0));
      expect(_monsterHp(builder), 1500);
    });

    test('minHitBasedOnMaxHit raises min hit', () {
      final stats = MonsterCombatStats.fromAction(
        _monster(passives: [_passive('melvorF:EventPassive4')]),
        numberMultiplier: 10,
      );
      expect(stats.minHit, 1 + (stats.maxHit * 40 / 100).floor());
    });
  });

  group('attack-style immunity (Character.isImmuneTo)', () {
    MonsterCombatant view(CombatAction monster, CombatType player) =>
        MonsterCombatant(
          monster,
          MonsterModifiers(monster.passives),
          opponentType: player,
          numberMultiplier: 10,
        );

    test('a proficiency is immune to the other two styles', () {
      final monster = _monster(
        passives: [_passive('melvorF:MeleeProficiency')],
      );
      expect(view(monster, CombatType.melee).isImmuneToOpponent, isFalse);
      expect(view(monster, CombatType.ranged).isImmuneToOpponent, isTrue);
      expect(view(monster, CombatType.magic).isImmuneToOpponent, isTrue);
    });

    test('otherStyleImmunity is immune to every style but its own', () {
      final monster = _monster(
        passives: [_passive('melvorF:AfflictedMight')],
        attackType: AttackType.ranged,
      );
      expect(view(monster, CombatType.ranged).isImmuneToOpponent, isFalse);
      expect(view(monster, CombatType.melee).isImmuneToOpponent, isTrue);
    });

    test("the player's attacks never hit an immune monster", () {
      final monster = _monster(
        passives: [_passive('melvorF:RangedProficiency')],
      );
      final builder = StateUpdateBuilder(_fighting(monster, playerTicks: 1));
      consumeTicks(builder, 1, random: _FixedRandom(0));
      expect(_monsterHp(builder), 1000);
    });
  });

  test('rebirthChance brings a killed monster back at full health', () {
    final monster = _monster(passives: [_passive('melvorF:Rebirth')]);
    final builder = StateUpdateBuilder(
      _fighting(monster, monsterHp: 1, playerTicks: 1),
    );
    consumeTicks(builder, 1, random: _FixedRandom(0));
    expect(_monsterHp(builder), 1000);
  });

  test('reflectDamage hurts the player for a share of the hit', () {
    final monster = _monster(passives: [_passive('melvorD:SwingFirst')]);
    final builder = StateUpdateBuilder(_fighting(monster, playerTicks: 1));
    final maxHp = builder.state.maxPlayerHp;
    consumeTicks(builder, 1, random: _FixedRandom(0));
    final dealt = 1000 - _monsterHp(builder);
    expect(dealt, greaterThan(0));
    expect(builder.state.playerHp, maxHp - (dealt * 20 / 100).floor());
  });

  test('a monster crit deals 150% damage', () {
    final monster = _monster(
      passives: [
        _with(const {'critChance': 100}),
      ],
      jabs: true,
    );
    final builder = StateUpdateBuilder(_fighting(monster, monsterTicks: 1));
    final maxHp = builder.state.maxPlayerHp;
    consumeTicks(builder, 1, random: Random(0));
    expect(builder.state.playerHp, maxHp - 15);
  });

  group('globalEvasionHPScaling (Character.modifyEvasion)', () {
    test('scales evasion by the share of hitpoints left', () {
      expect(CombatCalculator.evasionHpScale(0, 50), 1);
      expect(CombatCalculator.evasionHpScale(1.3, 100), closeTo(1.3, 1e-9));
      expect(CombatCalculator.evasionHpScale(1.3, 50), closeTo(0.65, 1e-9));
    });

    test('a hurt monster with FleetingDefence is easier to hit', () {
      final monster = MonsterCombatStats.fromAction(
        _monster(passives: [_passive('melvorF:FleetingDefence')]),
        numberMultiplier: 10,
      );
      final player = computePlayerStats(
        GlobalState.test(testRegistries),
        conditionContext: ConditionContext.empty,
      );
      double chance(double scale) => CombatCalculator.playerHitChance(
        player,
        monster,
        AttackType.melee,
        evasionScale: scale,
      );
      final full = chance(CombatCalculator.evasionHpScale(1.3, 100));
      final hurt = chance(CombatCalculator.evasionHpScale(1.3, 10));
      expect(full, lessThan(chance(1)));
      expect(hurt, greaterThan(chance(1)));
    });
  });
}
