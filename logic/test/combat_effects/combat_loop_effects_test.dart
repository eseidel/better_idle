import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

CombatEffectRegistry get _effects => testRegistries.combatEffects;

CombatPassive _passive(String id) => _effects.passive(MelvorId(id));

/// A sturdy, accurate monster that hits for little.
CombatAction _monster({
  String name = 'Brute',
  List<CombatPassive> passives = const [],
}) => CombatAction(
  id: ActionId.test(Skill.combat, name),
  name: name,
  levels: const MonsterLevels(
    hitpoints: 10000,
    attack: 99,
    strength: 1,
    defense: 1,
    ranged: 1,
    magic: 1,
  ),
  attackType: AttackType.melee,
  attackSpeed: 2.4,
  lootChance: 0,
  minGpDrop: 0,
  maxGpDrop: 0,
  equipmentStats: const EquipmentStats({'stabAttackBonus': 2000}),
  passives: passives,
);

/// A player who survives a few hits.
const Map<Skill, SkillState> _sturdy = {
  Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
};

Registries _registries(CombatAction monster) => Registries.test(
  actions: [monster],
  combat: CombatRegistry.test([monster]),
  combatEffects: _effects,
);

/// Effects made by applying [effectIds] (in order) to [to] through the
/// engine, so they carry whatever their EffectApplied behaviors set.
CombatEffectsState _applied(CombatSide to, List<String> effectIds) {
  final battle = EffectBattle(
    registry: _effects,
    random: Random(0),
    state: CombatEffectsState.none,
    player: _NullView(),
    monster: _NullView(),
    playerHp: 1000,
    monsterHp: 1000,
    numberMultiplier: 10,
  );
  for (final id in effectIds) {
    battle.applyEffect(_effects.effect(MelvorId(id)), to: to, by: to.opponent);
  }
  return battle.state;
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

/// A state mid-fight against [monster] with [effects] active.
GlobalState _fighting(
  CombatAction monster,
  CombatEffectsState effects, {
  int monsterHp = 100000,
  int playerTicks = 100,
  int monsterTicks = 100,
}) => GlobalState.test(
  _registries(monster),
  skillStates: _sturdy,
  activeActivity: CombatActivity(
    context: MonsterCombatContext(monsterId: monster.id.localId),
    progress: CombatProgressState(
      monsterHp: monsterHp,
      playerAttackTicksRemaining: playerTicks,
      monsterAttackTicksRemaining: monsterTicks,
      effects: effects,
    ),
    progressTicks: 0,
    totalTicks: 24,
  ),
);

void main() {
  setUpAll(loadTestRegistries);

  const burn = MelvorId('melvorD:Burn');
  const stun = MelvorId('melvorD:Stun');

  test('monsters load their passives', () {
    final monster = testRegistries.combat.monsters.firstWhere(
      (m) => m.passives.isNotEmpty,
    );
    expect(monster.passives.first.name, isNotEmpty);
  });

  test("a passive's applicator burns the player, who then takes DoT "
      'damage between attacks', () {
    final monster = _monster(passives: [_passive('melvorF:BurningII')]);
    final state = GlobalState.test(
      _registries(monster),
      skillStates: _sturdy,
    ).startAction(monster, random: Random(0));
    final builder = StateUpdateBuilder(state);
    // Spawn, then the monster's first attack lands (100% burn on hit).
    consumeTicks(builder, 60, random: Random(1));
    final combat = builder.state.combatProgress!;
    expect(combat.effects.player[burn], isNotNull);
    expect(combat.monsterAttackTicksRemaining, greaterThan(3));

    // Burn procs every 3 ticks with no attack in between.
    final hp = builder.state.playerHp;
    consumeTicks(builder, 3, random: Random(1));
    expect(builder.state.playerHp, lessThan(hp));

    // A save mid-burn resumes it.
    final activity = builder.state.activeActivity! as CombatActivity;
    final restored = CombatActivity.fromJson(activity.toJson());
    expect(restored.progress.effects, activity.progress.effects);
  });

  test('a stunned monster skips its turn and is interrupted', () {
    final monster = _monster();
    final state = _fighting(
      monster,
      _applied(CombatSide.monster, ['melvorD:Stun']),
      monsterTicks: 1,
    );
    final builder = StateUpdateBuilder(state);
    final hp = builder.state.playerHp;
    consumeTicks(builder, 1, random: Random(1));
    final combat = builder.state.combatProgress!;
    expect(builder.state.playerHp, hp);
    expect(combat.effects.monster[stun], isNull);
    expect(
      combat.effects.monster[const MelvorId('melvorD:StunImmunity')],
      isNotNull,
    );
    expect(combat.monsterAttackTicksRemaining, 24);
  });

  test('monster death drops its effects; the player keeps theirs', () {
    final monster = _monster();
    final effects = _applied(CombatSide.monster, ['melvorD:Stun']).withSide(
      CombatSide.player,
      _applied(CombatSide.player, ['melvorD:Burn']).player,
    );
    // A stunned monster can't evade, so the player's hit lands.
    final state = _fighting(monster, effects, monsterHp: 1, playerTicks: 1);
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, 1, random: Random(1));
    final combat = builder.state.combatProgress!;
    expect(combat.isSpawning, isTrue);
    expect(combat.effects.monster.isEmpty, isTrue);
    expect(combat.effects.player[burn], isNotNull);
  });

  test('endOfTurnEvasion2 gives its holder Random Evasion: up to that '
      'much evasion every other turn, for three turns', () {
    // Midnight Valley's area effect gives enemies endOfTurnEvasion2.
    const evasive = CombatPassive(
      id: MelvorId('test:Evasive'),
      name: 'Evasive',
      modifiers: ModifierDataSet([
        ModifierData(
          name: 'endOfTurnEvasion2',
          entries: [ModifierEntry(value: 200)],
        ),
      ]),
    );
    final monster = _monster(passives: [evasive]);
    final state = GlobalState.test(
      _registries(monster),
      skillStates: _sturdy,
    ).startAction(monster, random: Random(0));
    final builder = StateUpdateBuilder(state);
    final spawn = builder.state.combatProgress!.spawnTicksRemaining!;
    consumeTicks(builder, spawn, random: Random(1));
    ActiveEffect? randomEvasion() => builder
        .state
        .combatProgress!
        .effects
        .monster[CombatEffectIds.randomEvasion];
    expect(randomEvasion(), isNotNull);
    expect(builder.state.combatProgress!.effects.player.isEmpty, isTrue);
    expect(randomEvasion()!.statGroups['stacks'] ?? 0, 0);

    // Watch the monster's turns (one per 24 ticks) for a few cycles.
    final stacks = <num>[];
    for (var i = 0; i < 10; i++) {
      consumeTicks(builder, 24, random: Random(i));
      stacks.add(randomEvasion()!.statGroups['stacks'] ?? 0);
    }
    expect(stacks.every((s) => s >= 0 && s <= 200), isTrue);
    // Two turns without, then three with: the buff comes and goes.
    expect(stacks.where((s) => s > 0), isNotEmpty);
    expect(stacks.where((s) => s == 0), isNotEmpty);
  });

  test('StartOfFight applicators run when the monster spawns', () {
    final monster = _monster(passives: [_passive('melvorF:UndeadI')]);
    final state = GlobalState.test(
      _registries(monster),
      skillStates: _sturdy,
    ).startAction(monster, random: Random(0));
    final builder = StateUpdateBuilder(state);
    final spawn = builder.state.combatProgress!.spawnTicksRemaining!;
    consumeTicks(builder, spawn, random: Random(1));
    expect(
      builder.state.combatProgress!.effects.monster[const MelvorId(
        'melvorD:EndOfTurnCurrentHealing',
      )],
      isNotNull,
    );
  });

  group('effect modifiers', () {
    test("apply to the player's stats while fighting", () {
      final monster = _monster();
      final calm = _fighting(monster, CombatEffectsState.none);
      final weakened = _fighting(
        monster,
        _applied(CombatSide.player, [
          for (var i = 0; i < 3; i++) 'melvorD:DecreasedEvasionStacking',
        ]),
      );
      final calmStats = computePlayerStats(
        calm,
        conditionContext: ConditionContext.empty,
      );
      final weakenedStats = computePlayerStats(
        weakened,
        conditionContext: ConditionContext.empty,
      );
      expect(
        weakenedStats.meleeEvasion,
        (calmStats.meleeEvasion * 0.7).floor(),
      );
      // The global accuracyRating applies whatever the attack style.
      final shadowBurst = _effects.effects.firstWhere(
        (effect) => effect.id.localId == 'ShadowBurst0',
      );
      final blinded = computePlayerStats(
        _fighting(
          monster,
          _applied(CombatSide.player, [
            for (var i = 0; i < 10; i++) shadowBurst.id.toJson(),
          ]),
        ),
        conditionContext: ConditionContext.empty,
      );
      expect(blinded.accuracy, (calmStats.accuracy * 0.9).floor());
      // The condition context sees the effect's groups.
      final context = weakened.buildCombatConditionContext(
        enemyAction: monster,
        enemyCurrentHp: 1,
      );
      expect(context.activeEffectGroups, {'player:melvorD:Debuff'});
      final stunned = _fighting(
        monster,
        _applied(CombatSide.monster, ['melvorD:Stun']),
      );
      expect(
        stunned
            .buildCombatConditionContext(
              enemyAction: monster,
              enemyCurrentHp: 1,
            )
            .activeEffectGroups,
        contains('enemy:melvorD:StunLike'),
      );
    });

    test('effect-group scoped modifiers count only within their group', () {
      final monster = _monster();
      // Ice Prison adds 30% damage taken while its holder is stunned.
      PlayerCombatant playerWith(List<String> effectIds) => PlayerCombatant(
        _fighting(monster, _applied(CombatSide.player, effectIds)),
        () => ConditionContext.empty,
      );
      final imprisoned = playerWith(['melvorF:IcePrison1']);
      expect(imprisoned.modifier('damageTaken'), 0);
      expect(
        imprisoned.modifier(
          'damageTaken',
          effectGroups: {EffectGroupIds.stunLike},
        ),
        30,
      );
      // Stun's own 30% plus Ice Prison's.
      expect(
        playerWith([
          'melvorF:IcePrison1',
          'melvorD:Stun',
        ]).modifier('damageTaken'),
        60,
      );
      final player = imprisoned;
      expect(player.level('Hitpoints'), greaterThan(0));
      expect(player.level('Corruption'), 0);
      expect(player.stat('evasion.melee'), player.stats.meleeEvasion);
      expect(player.isBoss, isFalse);
    });

    test("apply to the monster's stats, cached per effects", () {
      final monster = _monster();
      final base = MonsterCombatStats.fromAction(monster, numberMultiplier: 10);
      final effects = EffectContributions.of(
        _applied(CombatSide.monster, [
          'melvorD:DecreasedEvasionStacking',
        ]).monster,
        _effects,
      );
      final weakened = MonsterCombatStats.withEffects(
        monster,
        effects,
        numberMultiplier: 10,
      );
      expect(weakened.meleeEvasion, (base.meleeEvasion * 0.9).floor());
      expect(
        identical(
          weakened,
          MonsterCombatStats.withEffects(
            monster,
            effects,
            numberMultiplier: 10,
          ),
        ),
        isTrue,
      );
      expect(
        identical(
          MonsterCombatStats.withEffects(
            monster,
            EffectContributions.none,
            numberMultiplier: 10,
          ),
          base,
        ),
        isTrue,
      );
    });
  });

  group('passives', () {
    test('modify monster stats', () {
      final plain = MonsterCombatStats.fromAction(
        _monster(),
        numberMultiplier: 10,
      );
      final cheating = MonsterCombatStats.fromAction(
        _monster(
          name: 'Cheater',
          passives: [_passive('melvorD:CheatsEnabled')],
        ),
        numberMultiplier: 10,
      );
      // +25% accuracy, evasion and max hit; -10% attack interval, rounded
      // down to Melvor's 50 ms tick.
      expect(cheating.accuracy, (plain.accuracy * 1.25).floor());
      expect(cheating.meleeEvasion, (plain.meleeEvasion * 1.25).floor());
      expect(cheating.maxHit, (plain.maxHit * 1.25).floor());
      expect(cheating.attackSpeed, 2.15);
    });

    test('scope immunity to effect groups', () {
      final monster = _monster(
        passives: [_passive('melvorD:NothingPersonalKid')],
      );
      final view = MonsterCombatant(
        monster,
        MonsterModifiers(monster.passives),
        opponentType: CombatType.melee,
        numberMultiplier: 10,
      );
      expect(
        view.modifier(
          'effectImmunity',
          effectGroups: {EffectGroupIds.stunLike},
        ),
        1,
      );
      expect(view.modifier('effectImmunity'), 0);
      expect(view.level('Attack'), 99);
      expect(view.level('Corruption'), 0);
      expect(view.stat('accuracy'), view.stats.accuracy);
      expect(view.stat('maxHitpoints'), monster.maxHp(10));
      expect(view.stat('attackInterval'), 2400);
      expect(view.isBoss, isFalse);
      expect(view.resistance, 0);
      expect(view.applyDamageModifiers(10), 10 * (1 - 0.25 * 0));
    });
  });
}
