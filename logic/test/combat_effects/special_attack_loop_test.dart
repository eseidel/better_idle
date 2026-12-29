import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

CombatEffectRegistry get _base => testRegistries.combatEffects;

/// An unavoidable attack of [hits] hits of 10 damage, 100 ms apart.
SpecialAttack _barrage({
  String id = 'test:Barrage',
  int hits = 3,
  num lifesteal = 0,
  bool dragonbreath = false,
  ConsumedEffect? consumes,
  List<EffectApplicator> onhit = const [],
}) => SpecialAttack(
  id: MelvorId(id),
  name: 'Barrage',
  damage: const [
    DamageRoll(
      character: DamageRollCharacter.attacker,
      maxRoll: DamageRollType.fixed,
      maxPercent: 1,
      roll: false,
    ),
  ],
  cantMiss: true,
  attackCount: hits,
  attackIntervalMs: 100,
  lifesteal: lifesteal,
  isDragonbreath: dragonbreath,
  consumesEffect: consumes,
  onhitEffects: onhit,
);

/// The base registry plus [attacks].
CombatEffectRegistry _registry(List<SpecialAttack> attacks) =>
    CombatEffectRegistry(
      effects: _base.effects.toList(),
      groups: _base.groups.toList(),
      tables: _base.tables.toList(),
      passives: _base.passives.toList(),
      attacks: [..._base.attacks, ...attacks],
    );

/// A sturdy monster that always uses [attack].
CombatAction _monster(SpecialAttack attack) => CombatAction(
  id: ActionId.test(Skill.combat, 'Brute'),
  name: 'Brute',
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
  attacks: AttackSelection([(attack: attack, chance: 100)]),
);

const Map<Skill, SkillState> _sturdy = {
  Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
};

/// Mid-fight against [monster], whose attack is due in [monsterTicks] and
/// the player's much later.
GlobalState _fighting(
  CombatAction monster,
  CombatEffectRegistry registry, {
  int monsterTicks = 1,
  int playerTicks = 1000,
  int monsterHp = 50000,
  CombatEffectsState effects = CombatEffectsState.none,
  Equipment equipment = const Equipment(
    foodSlots: [null, null, null],
    selectedFoodSlot: 0,
  ),
}) => GlobalState.test(
  Registries.test(
    actions: [monster],
    combat: CombatRegistry.test([monster]),
    combatEffects: registry,
  ),
  skillStates: _sturdy,
  equipment: equipment,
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

CombatProgressState _progress(StateUpdateBuilder builder) =>
    (builder.state.activeActivity! as CombatActivity).progress;

void main() {
  setUpAll(loadTestRegistries);

  group('monster special attacks', () {
    test('a multi-hit attack hits every interval, then ends its turn', () {
      final barrage = _barrage();
      final monster = _monster(barrage);
      final builder = StateUpdateBuilder(
        _fighting(monster, _registry([barrage])),
      );
      final maxHp = builder.state.maxPlayerHp;

      consumeTicks(builder, 1, random: Random(0));
      var progress = _progress(builder);
      expect(progress.attacks.monster, isNotNull);
      expect(progress.attacks.monster!.attackId, barrage.id);
      expect(progress.attacks.monster!.hitsDone, 1);
      expect(progress.attacks.monster!.continues, isTrue);
      // The next hit comes after the attack's interval, not the monster's.
      expect(progress.monsterAttackTicksRemaining, 1);
      expect(builder.state.playerHp, maxHp - 10);

      consumeTicks(builder, 2, random: Random(0));
      progress = _progress(builder);
      expect(builder.state.playerHp, maxHp - 30);
      expect(progress.attacks.monster!.hitsDone, 3);
      expect(progress.attacks.monster!.continues, isFalse);
      // Back to the monster's own attack interval.
      expect(progress.monsterAttackTicksRemaining, 24);
    });

    test('the attack state survives a JSON round trip', () {
      const attacks = CombatAttacksState(
        monster: SpecialAttackProgress(
          attackId: MelvorId('test:Barrage'),
          hitsDone: 2,
          hitsLanded: 1,
          continues: true,
        ),
      );
      const progress = CombatProgressState(
        monsterHp: 1,
        playerAttackTicksRemaining: 1,
        monsterAttackTicksRemaining: 1,
        attacks: attacks,
      );
      final json = progress.toJson();
      expect(CombatProgressState.fromJson(json).attacks, attacks);
      expect(CombatAttacksState.none.toJson(), isNull);
    });

    test('lifesteal heals the monster by a share of the damage', () {
      final barrage = _barrage(hits: 1, lifesteal: 50);
      final monster = _monster(barrage);
      final builder = StateUpdateBuilder(
        _fighting(monster, _registry([barrage]), monsterHp: 1000),
      );
      consumeTicks(builder, 1, random: Random(0));
      // 10 damage, 50% lifesteal.
      expect(_progress(builder).monsterHp, 1005);
    });

    test("dragonbreath is scaled by the player's dragonBreathDamage", () {
      final breath = _barrage(hits: 1, dragonbreath: true);
      final monster = _monster(breath);
      final shield = Item.test(
        'Dragonfire Shield',
        gp: 1,
        modifiers: ModifierDataSet.fromJson(const {
          'dragonBreathDamage': -50,
        }, namespace: 'melvorD'),
      );
      final builder = StateUpdateBuilder(
        _fighting(
          monster,
          _registry([breath]),
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.shield: shield},
          ),
        ),
      );
      final maxHp = builder.state.maxPlayerHp;
      consumeTicks(builder, 1, random: Random(0));
      expect(builder.state.playerHp, maxHp - 5);
    });

    test('an attack consuming an effect adds a hit per stack, then '
        'removes it', () {
      const mark = MelvorId('melvorF:MarkOfDeath');
      final reap = _barrage(
        hits: 1,
        consumes: (effectId: mark, parameter: 'stacks'),
      );
      final monster = _monster(reap);
      final battle = EffectBattle(
        registry: _base,
        random: Random(0),
        state: CombatEffectsState.none,
        player: const NullCombatantView(),
        monster: const NullCombatantView(),
        playerHp: 1000,
        monsterHp: 1000,
        numberMultiplier: 10,
      );
      final markEffect = _base.effect(mark);
      for (var i = 0; i < 2; i++) {
        battle.applyEffect(
          markEffect,
          to: CombatSide.player,
          by: CombatSide.monster,
        );
      }
      final stacks = battle.parameterOf(CombatSide.player, mark, 'stacks');
      expect(stacks, 2);
      final builder = StateUpdateBuilder(
        _fighting(monster, _registry([reap]), effects: battle.state),
      );
      // One hit plus two stacks.
      consumeTicks(builder, 3, random: Random(0));
      final progress = _progress(builder);
      expect(progress.attacks.monster!.hitsDone, 3);
      expect(progress.attacks.monster!.continues, isFalse);
      expect(progress.effects.player[mark], isNull);
    });

    test('a stun ends a multi-hit attack', () {
      const stun = MelvorId('melvorD:Stun');
      final barrage = _barrage(
        hits: 5,
        onhit: const [
          EffectApplicator(
            selection: SingleEffect(stun),
            targetOverride: EffectTarget.self,
          ),
        ],
      );
      final monster = _monster(barrage);
      final builder = StateUpdateBuilder(
        _fighting(monster, _registry([barrage])),
      );
      consumeTicks(builder, 1, random: Random(0));
      final progress = _progress(builder);
      expect(progress.attacks.monster!.hitsDone, 1);
      expect(progress.attacks.monster!.continues, isFalse);
      expect(progress.monsterAttackTicksRemaining, greaterThan(1));
    });
  });

  group('player special attacks', () {
    test("a worn weapon's specials are chosen by its style", () {
      final barrage = _barrage();
      final registry = _registry([barrage]);
      final sword = Item.test(
        'Barrage Sword',
        gp: 1,
        specialAttacks: [(attackId: barrage.id, chance: 40)],
      );
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: sword},
      );
      final selection = playerAttackSelection(
        equipment: equipment,
        combatType: CombatType.melee,
        spell: null,
        registry: registry,
      );
      expect(selection.attacks.first, (attack: barrage, chance: 40));
      expect(selection.attacks.last.chance, 60);
      // Cached per equipment.
      expect(
        playerAttackSelection(
          equipment: equipment,
          combatType: CombatType.melee,
          spell: null,
          registry: registry,
        ),
        same(selection),
      );

      final rangedOnly = registry.attack(const MelvorId('melvorD:TopazShots'));
      final bow = Item.test(
        'Gem Bow',
        gp: 1,
        specialAttacks: [(attackId: rangedOnly.id, chance: null)],
      );
      final melee = playerAttackSelection(
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.weapon: bow},
        ),
        combatType: CombatType.melee,
        spell: null,
        registry: registry,
      );
      expect(melee.hasSpecials, isFalse);
    });

    test('the player makes every hit of a weapon special', () {
      final barrage = _barrage();
      final registry = _registry([barrage]);
      final sword = Item.test(
        'Barrage Sword',
        gp: 1,
        specialAttacks: [(attackId: barrage.id, chance: 100)],
      );
      final monster = _monster(SpecialAttack.normal);
      final builder = StateUpdateBuilder(
        _fighting(
          monster,
          registry,
          monsterTicks: 1000,
          playerTicks: 1,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.weapon: sword},
          ),
        ),
      );
      consumeTicks(builder, 3, random: Random(0));
      final progress = _progress(builder);
      expect(progress.attacks.player!.hitsDone, 3);
      expect(progress.attacks.player!.continues, isFalse);
      expect(progress.monsterHp, 50000 - 30);
    });

    // Player.rewardXPAndPetsForDamage: Prayer XP only while attackCount is 1.
    test('only the first hit of an attack gives Prayer XP', () {
      final barrage = _barrage();
      final monster = _monster(SpecialAttack.normal);
      final prayer = testRegistries.prayers.byId(
        const MelvorId('melvorF:Thick_Skin'),
      );
      final sword = Item.test(
        'Barrage Sword',
        gp: 1,
        specialAttacks: [(attackId: barrage.id, chance: 100)],
      );
      double prayerXpAfter(int hits) {
        final state = GlobalState.test(
          Registries.test(
            actions: [monster],
            combat: CombatRegistry.test([monster]),
            combatEffects: _registry([barrage]),
            prayers: testRegistries.prayers,
          ),
          skillStates: _sturdy,
          prayer: PrayerState(points: 1000, active: {prayer.id}),
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.weapon: sword},
          ),
          activeActivity: CombatActivity(
            context: MonsterCombatContext(monsterId: monster.id.localId),
            progress: const CombatProgressState(
              monsterHp: 50000,
              playerAttackTicksRemaining: 1,
              monsterAttackTicksRemaining: 1000,
            ),
            progressTicks: 0,
            totalTicks: 24,
          ),
        );
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, hits, random: Random(0));
        expect(_progress(builder).attacks.player!.hitsDone, hits);
        return builder.build().skillState(Skill.prayer).xp.toDouble();
      }

      expect(prayerXpAfter(1), greaterThan(0));
      expect(prayerXpAfter(3), prayerXpAfter(1));
    });

    test('disabledSpecialAttacks leaves only the normal attack', () {
      final barrage = _barrage();
      final registry = _registry([barrage]);
      Item sword({bool disabled = false}) => Item.test(
        'Barrage Sword',
        gp: 1,
        specialAttacks: [(attackId: barrage.id, chance: 100)],
        modifiers: disabled
            ? ModifierDataSet.fromJson(const {
                'disabledSpecialAttacks': 1,
              }, namespace: 'melvorD')
            : const ModifierDataSet([]),
      );
      MelvorId? playerAttack(Item weapon) {
        final builder = StateUpdateBuilder(
          _fighting(
            _monster(SpecialAttack.normal),
            registry,
            monsterTicks: 1000,
            playerTicks: 1,
            equipment: Equipment(
              foodSlots: const [null, null, null],
              selectedFoodSlot: 0,
              gearSlots: {EquipmentSlot.weapon: weapon},
            ),
          ),
        );
        consumeTicks(builder, 1, random: Random(0));
        return _progress(builder).attacks.player?.attackId;
      }

      expect(playerAttack(sword()), barrage.id);
      expect(playerAttack(sword(disabled: true)), isNot(barrage.id));
    });
  });

  // Character.getAttackLifestealModifier: curseLifesteal counts while the
  // target isCursed (has an effect in the melvorD:Curse group).
  group('curse lifesteal', () {
    /// [side] with a curse (and, for the monster, a stun so the player's
    /// hit lands) applied through the engine.
    CombatEffectsState cursed(CombatSide side) {
      final curse = _base.effects.firstWhere(
        (effect) => effect.effectGroups.contains(EffectGroupIds.curse),
      );
      final battle = EffectBattle(
        registry: _base,
        random: Random(0),
        state: CombatEffectsState.none,
        player: const NullCombatantView(),
        monster: const NullCombatantView(),
        playerHp: 1000,
        monsterHp: 1000,
        numberMultiplier: 10,
      )..applyEffect(curse, to: side, by: side.opponent);
      if (side == CombatSide.monster) {
        battle.applyEffect(
          _base.effect(const MelvorId('melvorD:Stun')),
          to: side,
          by: side.opponent,
        );
      }
      return battle.state;
    }

    test('heals a monster whose target is cursed', () {
      final barrage = _barrage(hits: 1);
      final monster = CombatAction(
        id: ActionId.test(Skill.combat, 'Leech'),
        name: 'Leech',
        levels: _monster(barrage).levels,
        attackType: AttackType.melee,
        attackSpeed: 2.4,
        lootChance: 0,
        minGpDrop: 0,
        maxGpDrop: 0,
        attacks: AttackSelection([(attack: barrage, chance: 100)]),
        passives: [
          CombatPassive(
            id: const MelvorId('test:CursedLifesteal'),
            name: 'Cursed Lifesteal',
            modifiers: ModifierDataSet.fromJson(const {
              'curseLifesteal': 50,
            }, namespace: 'melvorD'),
          ),
        ],
      );
      int hpAfterHit(CombatEffectsState effects) {
        final builder = StateUpdateBuilder(
          _fighting(
            monster,
            _registry([barrage]),
            monsterHp: 1000,
            effects: effects,
          ),
        );
        consumeTicks(builder, 1, random: Random(0));
        return _progress(builder).monsterHp;
      }

      expect(hpAfterHit(CombatEffectsState.none), 1000);
      // 10 damage, 50% curse lifesteal.
      expect(hpAfterHit(cursed(CombatSide.player)), 1005);
    });

    test('heals a player whose target is cursed', () {
      final barrage = _barrage(hits: 1);
      final monster = _monster(barrage);
      final ring = Item.test(
        'Curse Ring',
        gp: 1,
        modifiers: ModifierDataSet.fromJson(const {
          'curseLifesteal': 100,
        }, namespace: 'melvorD'),
      );
      int healed(CombatEffectsState effects) {
        final builder = StateUpdateBuilder(
          _fighting(
            monster,
            _registry([barrage]),
            playerTicks: 1,
            monsterTicks: 1000,
            effects: effects,
            equipment: Equipment(
              foodSlots: const [null, null, null],
              selectedFoodSlot: 0,
              gearSlots: {EquipmentSlot.ring: ring},
            ),
          ),
        )..setHealth(const HealthState(lostHp: 900));
        consumeTicks(builder, 1, random: Random(0));
        return 900 - builder.state.health.lostHp;
      }

      final stunOnly = _base.effect(const MelvorId('melvorD:Stun'));
      final stunned = EffectBattle(
        registry: _base,
        random: Random(0),
        state: CombatEffectsState.none,
        player: const NullCombatantView(),
        monster: const NullCombatantView(),
        playerHp: 1000,
        monsterHp: 1000,
        numberMultiplier: 10,
      )..applyEffect(stunOnly, to: CombatSide.monster, by: CombatSide.player);
      expect(healed(stunned.state), 0);
      expect(healed(cursed(CombatSide.monster)), greaterThan(0));
    });
  });

  test('cantMiss needs the attack its minimum accuracy', () {
    const attack = SpecialAttack(
      id: MelvorId('test:Gust'),
      name: 'Gust',
      damage: [],
      cantMiss: true,
      minAccuracy: 20000,
    );
    expect(attack.cantMissWith(19999), isFalse);
    expect(attack.cantMissWith(20000), isTrue);
    expect(SpecialAttack.normal.cantMissWith(1e9), isFalse);
  });
}
