import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

CombatPassive _passive(Map<String, num> modifiers) => CombatPassive(
  id: const MelvorId('test:Regen'),
  name: 'Regen',
  modifiers: ModifierDataSet([
    for (final MapEntry(:key, :value) in modifiers.entries)
      ModifierData(
        name: key,
        entries: [ModifierEntry(value: value)],
      ),
  ]),
);

/// A sturdy monster (100000 HP) that rarely hits the player.
CombatAction _monster(Map<String, num> modifiers) => CombatAction(
  id: ActionId.test(Skill.combat, 'Troll'),
  name: 'Troll',
  levels: const MonsterLevels(
    hitpoints: 10000,
    attack: 1,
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
  passives: [if (modifiers.isNotEmpty) _passive(modifiers)],
);

const Map<Skill, SkillState> _strong = {
  Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
  Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
  Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
};

Registries _registries(CombatAction monster) => Registries.test(
  actions: [monster],
  combat: CombatRegistry.test([monster]),
  combatEffects: testRegistries.combatEffects,
);

/// Mid-fight against [monster] at [monsterHp], its regen due in
/// [regenTicks]; no attack for 100 ticks.
GlobalState _fighting(
  CombatAction monster, {
  required int monsterHp,
  int regenTicks = 1,
  int buffered = 0,
  int playerTicks = 100,
  CombatEffectsState effects = CombatEffectsState.none,
}) => GlobalState.test(
  _registries(monster),
  skillStates: _strong,
  activeActivity: CombatActivity(
    context: MonsterCombatContext(monsterId: monster.id.localId),
    progress: CombatProgressState(
      monsterHp: monsterHp,
      playerAttackTicksRemaining: playerTicks,
      monsterAttackTicksRemaining: 100,
      effects: effects,
      monsterRegen: MonsterRegenState(
        ticksRemaining: regenTicks,
        buffered: buffered,
      ),
    ),
    progressTicks: 0,
    totalTicks: 24,
  ),
);

GlobalState _run(GlobalState state, int ticks) {
  final builder = StateUpdateBuilder(state);
  consumeTicks(builder, ticks, random: Random(1));
  return builder.build();
}

/// Enemy.regen (enemy.js) on the Character.hpRegenInterval timer.
void main() {
  setUpAll(loadTestRegistries);

  group('HpRegenParams.monsterHeal', () {
    int? heal(
      Map<String, num> values, {
      int hp = 500,
      int maxHp = 1000,
      int buffered = 0,
    }) => HpRegenParams.monsterHeal(
      (name) => values[name] ?? 0,
      hp: hp,
      maxHp: maxHp,
      buffered: buffered,
      numberMultiplier: 10,
    );

    test('10 x flatHPRegen, buffered, and a percent of max HP', () {
      expect(heal({}), 0);
      expect(heal({'flatHPRegen': 2}), 20);
      expect(heal({}, buffered: 7), 7);
      expect(heal({'hitpointRegeneration': 2.5}), 25);
    });

    test('never past max HP', () {
      expect(heal({'hitpointRegeneration': 100}, hp: 990), 10);
      expect(heal({'hitpointRegeneration': 100}, hp: 1000), 0);
    });

    test('null under disableHPRegeneration', () {
      expect(heal({'disableHPRegeneration': 1, 'flatHPRegen': 2}), isNull);
    });
  });

  group('MonsterRegenState', () {
    num none(String name) => 0;
    num scratch(String name) => name == 'hitpointRegeneration' ? 2.5 : 0;

    test('afterHit buffers regenPerDamageTaken percent of the damage', () {
      const regen = MonsterRegenState(ticksRemaining: 5);
      // Character.attack: floor(damage * regenPerDamageTaken / 100).
      expect(
        regen.afterHit(33, 50),
        const MonsterRegenState(ticksRemaining: 5, buffered: 16),
      );
      expect(regen.afterHit(33, 0), regen);
    });

    test('advance counts down, then heals and starts over', () {
      const regen = MonsterRegenState(ticksRemaining: 5, buffered: 3);
      final waiting = regen.advance(
        4,
        scratch,
        hp: 100,
        maxHp: 1000,
        numberMultiplier: 10,
      );
      expect(waiting.hp, 100);
      expect(
        waiting.regen,
        const MonsterRegenState(ticksRemaining: 1, buffered: 3),
      );
      // 3 buffered + 2.5% of 1000.
      final healed = regen.advance(
        5,
        scratch,
        hp: 100,
        maxHp: 1000,
        numberMultiplier: 10,
      );
      expect(healed.hp, 128);
      expect(healed.regen, const MonsterRegenState(ticksRemaining: 100));
    });

    test('a dead monster does not regenerate', () {
      const regen = MonsterRegenState(ticksRemaining: 1, buffered: 3);
      expect(
        regen.advance(1, none, hp: 0, maxHp: 1000, numberMultiplier: 10).hp,
        0,
      );
    });
  });

  test('a regen interval is 10s plus flatRegenerationInterval, at least '
      '2.5s', () {
    expect(HpRegenParams.intervalTicks(0), 100);
    expect(HpRegenParams.intervalTicks(-2000), 80);
    expect(HpRegenParams.intervalTicks(-9000), 25);
  });

  test('the regen timer starts when the monster spawns', () {
    final monster = _monster(const {'flatRegenerationInterval': -2000});
    final state = GlobalState.test(
      _registries(monster),
      skillStates: _strong,
    ).startAction(monster, random: Random(0));
    final spawn = state.combatProgress!.spawnTicksRemaining!;
    expect(state.combatProgress!.monsterRegen, isNull);
    final spawned = _run(state, spawn);
    expect(
      spawned.combatProgress!.monsterRegen,
      const MonsterRegenState(ticksRemaining: 80),
    );
  });

  test('hitpointRegeneration heals the monster when its timer is due', () {
    // Just a Scratch / Afflicted Vitality style regen.
    final monster = _monster(const {'hitpointRegeneration': 2.5});
    final after = _run(_fighting(monster, monsterHp: 50000), 1);
    final combat = after.combatProgress!;
    expect(combat.monsterHp, 50000 + 2500);
    expect(combat.monsterRegen, const MonsterRegenState(ticksRemaining: 100));
  });

  test('the timer counts down between events', () {
    final monster = _monster(const {'hitpointRegeneration': 2.5});
    final after = _run(
      _fighting(monster, monsterHp: 50000, regenTicks: 50),
      30,
    );
    expect(after.combatProgress!.monsterHp, 50000);
    expect(
      after.combatProgress!.monsterRegen,
      const MonsterRegenState(ticksRemaining: 20),
    );
  });

  test('regenPerDamageTaken buffers regen from hits, spent next regen', () {
    final monster = _monster(const {'regenPerDamageTaken': 50});
    // A stunned monster can't evade, so the player's hit lands.
    final stunned = CombatEffectsState.none.withSide(
      CombatSide.monster,
      _stun(),
    );
    final hit = _run(
      _fighting(
        monster,
        monsterHp: 50000,
        regenTicks: 10,
        playerTicks: 1,
        effects: stunned,
      ),
      1,
    ).combatProgress!;
    final dealt = 50000 - hit.monsterHp;
    expect(dealt, greaterThan(0));
    expect(hit.monsterRegen!.buffered, dealt ~/ 2);

    final healed = _run(
      _fighting(monster, monsterHp: hit.monsterHp, buffered: dealt ~/ 2),
      1,
    ).combatProgress!;
    expect(healed.monsterHp, hit.monsterHp + dealt ~/ 2);
    expect(healed.monsterRegen!.buffered, 0);
  });

  test('disableHPRegeneration keeps the buffer for later', () {
    final monster = _monster(const {'disableHPRegeneration': 1});
    final after = _run(
      _fighting(monster, monsterHp: 50000, buffered: 300),
      1,
    ).combatProgress!;
    expect(after.monsterHp, 50000);
    expect(
      after.monsterRegen,
      const MonsterRegenState(ticksRemaining: 100, buffered: 300),
    );
  });

  test('the regen state survives a save', () {
    const progress = CombatProgressState(
      monsterHp: 10,
      playerAttackTicksRemaining: 1,
      monsterAttackTicksRemaining: 1,
      monsterRegen: MonsterRegenState(ticksRemaining: 42, buffered: 7),
    );
    expect(
      CombatProgressState.fromJson(progress.toJson()).monsterRegen,
      progress.monsterRegen,
    );
  });
}

/// The monster's side with a stun applied through the engine.
CombatantEffects _stun() {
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
        testRegistries.combatEffects.effect(const MelvorId('melvorD:Stun')),
        to: CombatSide.monster,
        by: CombatSide.player,
      );
  return battle.state.monster;
}

class _NullView implements CombatantView {
  @override
  int get maxHitpoints => 1000;
  @override
  bool get isBoss => false;
  @override
  bool get isImmuneToOpponent => false;
  @override
  num get resistance => 0;
  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) => 0;
  @override
  num stat(String name) => 0;
  @override
  num level(String skill) => 1;
  @override
  num abyssalLevel(String skill) => 0;
  @override
  num applyDamageModifiers(num damage) => damage;
}
