// cspell:words Karn
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/combat_round.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// A Random that wins every roll and hits every attack.
class _Lucky implements Random {
  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

const _poison = MelvorId('melvorD:Poison');

Item _item(String id) => testItems.byId(MelvorId(id));

GlobalState _wearing(Map<EquipmentSlot, Item> gear) => GlobalState.test(
  testRegistries,
  equipment: Equipment(
    foodSlots: const [null, null, null],
    selectedFoodSlot: 0,
    gearSlots: gear,
  ),
);

EffectApplicator _applicator(
  String effectId, {
  num chance = 100,
  ApplicatorTrigger trigger = ApplicatorTrigger.hitWithAttack,
}) => EffectApplicator(
  selection: SingleEffect(MelvorId(effectId)),
  chance: chance,
  appliesWhen: trigger,
);

Set<MelvorId> _effectIds(GlobalState state) => {
  for (final merged in CombatRound.playerApplicatorsOf(state))
    (merged.applicator.selection as SingleEffect).effectId,
};

void main() {
  setUpAll(loadTestRegistries);

  test('items load the effects they apply', () {
    final ring = _item('melvorF:Poison_Virulence_Ring');
    final applicator = ring.combatEffects.single;
    expect((applicator.selection as SingleEffect).effectId, _poison);
    expect(applicator.chance, 20);
    expect(applicator.appliesWhen, ApplicatorTrigger.hitWithAttack);
  });

  test("the Fighter Amulet's stun needs a melee hit above 30% max HP", () {
    final amulet = _item('melvorF:Fighter_Amulet');
    final condition = amulet.combatEffects.single.condition!;
    final every = condition as AllApplicatorConditions;
    expect(every.conditions.first, isA<ModifierApplicatorCondition>());
    final damage = every.conditions.last as HitDamageCondition;
    expect(damage.damage, HitDamage.taken);
  });

  // Character.mergeEffectApplicator: matching applicators add chances.
  group('MergedApplicator.mergeAll', () {
    test('adds the chances of matching applicators', () {
      final merged = MergedApplicator.mergeAll([
        _applicator('melvorD:Poison', chance: 20),
        _applicator('melvorD:Poison', chance: 15),
      ]);
      expect(merged.single.chances.map((c) => c.chance), [20, 15]);
    });

    test('keeps different effects and triggers apart', () {
      final merged = MergedApplicator.mergeAll([
        _applicator('melvorD:Poison'),
        _applicator('melvorD:Burn'),
        _applicator(
          'melvorD:Poison',
          trigger: ApplicatorTrigger.hitByFirstAttack,
        ),
      ]);
      expect(merged, hasLength(3));
    });

    test('merges more sources into an existing list', () {
      final gear = MergedApplicator.mergeAll([
        _applicator('melvorD:Burn', chance: 10),
      ]);
      final merged = MergedApplicator.mergeAll([
        _applicator('melvorD:Burn', chance: 10),
      ], into: gear);
      expect(merged.single.chances, hasLength(2));
      expect(gear.single.chances, hasLength(1));
    });
  });

  group('player applicators', () {
    test('come from equipped gear and are reused with it', () {
      final state = _wearing({
        EquipmentSlot.ring: _item('melvorF:Poison_Virulence_Ring'),
      });
      final applicators = CombatRound.playerApplicatorsOf(state);
      expect(applicators.single.chances.single.chance, 20);
      expect(
        CombatRound.playerApplicatorsOf(state.copyWith()),
        same(applicators),
      );
      expect(CombatRound.playerApplicatorsOf(_wearing(const {})), isEmpty);
    });

    test("a ring's poison lands on the monster when the player hits", () {
      final monster = testRegistries.combatAction('Moss Giant');
      final state = _wearing({
        EquipmentSlot.ring: _item('melvorF:Poison_Virulence_Ring'),
      }).startAction(monster, random: Random(0));
      final builder = StateUpdateBuilder(state);
      final spawn = builder.state.combatProgress!.spawnTicksRemaining!;
      consumeTicks(builder, spawn, random: _Lucky());
      final attack = builder.state.combatProgress!.playerAttackTicksRemaining;
      consumeTicks(builder, attack, random: _Lucky());
      expect(builder.state.combatProgress!.effects.monster[_poison], isNotNull);
    });

    test('the attack spell adds its effect only when casting', () {
      // A castable stand-in: Into the Abyss's spells need abyssal levels.
      final standard = testRegistries.spells.spellbooks.first;
      final spell = AttackSpell(
        id: const MelvorId('test:Toxic_Bolt'),
        name: 'Toxic Bolt',
        level: 1,
        runes: const {},
        maxHit: 10,
        spellbookId: standard.id,
        combatEffects: [_applicator('melvorD:Poison', chance: 8)],
      );
      final registries = Registries.test(
        spells: SpellRegistry(
          spellbooks: [standard],
          attackSpells: [spell],
          curses: const [],
          auras: const [],
        ),
      );
      GlobalState mage(AttackStyle style) => GlobalState.test(
        registries,
        attackStyle: style,
        equipment: armedFor(style),
        spellSelection: SpellSelection(attackSpellId: spell.id),
      );
      expect(_effectIds(mage(AttackStyle.standard)), {_poison});
      expect(_effectIds(mage(AttackStyle.stab)), isEmpty);
    });

    // PotionManager provides its active potions' combat effects.
    test('the combat potion adds its effect while in effect', () {
      final hinder = _item('melvorF:Hinder_Potion_I');
      GlobalState drinking({required bool inUse}) => GlobalState.test(
        testRegistries,
        selectedPotions: {if (inUse) Skill.combat.id: hinder.id},
        potionChargesLeft: {if (inUse) Skill.combat.id: 3},
      );
      const slow = MelvorId('melvorF:ModifierSlow');
      expect(_effectIds(drinking(inUse: true)), {slow});
      expect(_effectIds(drinking(inUse: false)), isEmpty);
    });

    test('nothing lands without the ring', () {
      final monster = testRegistries.combatAction('Moss Giant');
      final state = _wearing(const {}).startAction(monster, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 60, random: _Lucky());
      expect(builder.state.combatProgress!.effects.monster[_poison], isNull);
    });
  });

  // Player.mergeInheritedEffectApplicators: found pets, prayers and the
  // aura bring their effects too. Only expansions give them any.
  group('expansion applicator sources', () {
    late Registries expansions;
    setUpAll(() async {
      expansions = await loadCachedRegistries(
        expansions: {Expansion.atlasOfDiscovery, Expansion.intoTheAbyss},
      );
    });

    // Into the Abyss gives every player the Corruption counter's
    // applicator (Corruption.addProvidedStats).
    const counter = MelvorId('melvorItA:CorruptionCounter');
    Set<MelvorId> ownEffectIds(GlobalState state) =>
        _effectIds(state)..remove(counter);

    test('Into the Abyss adds the Corruption counter', () {
      expect(_effectIds(GlobalState.test(expansions)), {counter});
    });

    test('a found pet adds its effect', () {
      final state = GlobalState.test(
        expansions,
        unlockedPets: {const MelvorId('melvorItA:KarnPet')},
      );
      expect(ownEffectIds(state), {const MelvorId('melvorD:Fear')});
      expect(ownEffectIds(GlobalState.test(expansions)), isEmpty);
    });

    test('an active prayer adds its effect while on', () {
      final state = GlobalState.test(
        expansions,
        prayer: PrayerState(active: {const MelvorId('melvorAoD:Maim')}),
      );
      expect(ownEffectIds(state), {const MelvorId('melvorF:ModifierSlow')});
    });

    test('the active aura adds its effect', () {
      GlobalState mage(AttackStyle style) => GlobalState.test(
        expansions,
        attackStyle: style,
        equipment: armedFor(style),
        skillStates: {
          Skill.magic: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
        },
        spellSelection: const SpellSelection(
          auraId: MelvorId('melvorAoD:Crystallization'),
        ),
      );
      expect(ownEffectIds(mage(AttackStyle.standard)), {
        const MelvorId('melvorD:Crystallize'),
      });
      // Melee can't use auras without attack-augmenting gear.
      expect(ownEffectIds(mage(AttackStyle.stab)), isEmpty);
    });

    test('are merged once while their sources are unchanged', () {
      final state = GlobalState.test(
        expansions,
        unlockedPets: {const MelvorId('melvorItA:KarnPet')},
        prayer: PrayerState(active: {const MelvorId('melvorAoD:Maim')}),
      );
      final applicators = CombatRound.playerApplicatorsOf(state);
      // The pet's, the prayer's and the Corruption counter's.
      expect(applicators, hasLength(3));
      expect(
        CombatRound.playerApplicatorsOf(state.copyWith()),
        same(applicators),
      );
      final prayerOff = state.copyWith(prayer: const PrayerState());
      expect(CombatRound.playerApplicatorsOf(prayerOff), hasLength(2));
    });
  });
}
