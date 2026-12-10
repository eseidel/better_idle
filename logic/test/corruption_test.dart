import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Always rolls [value], and the top of any integer range.
class _Fixed implements Random {
  _Fixed(this.value);
  final double value;
  @override
  double nextDouble() => value;
  @override
  int nextInt(int max) => max - 1;
  @override
  bool nextBool() => false;
}

void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  const intoTheAbyss = MelvorId('melvorItA:Into_The_Abyss');
  const corruption0 = MelvorId('melvorItA:Corruption0');
  const corruption1 = MelvorId('melvorItA:Corruption1');
  const moth = MelvorId('melvorItA:BlightedMoth');
  const depth1 = MelvorId('melvorItA:Depth1');

  const maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

  /// A player holding an Abyssal weapon, since Blighted monsters are
  /// immune to other damage.
  GlobalState player({bool unlocked = true}) => GlobalState.test(
    abyss,
    equipment: const Equipment.empty()
        .equipGear(
          abyss.items.byId(const MelvorId('melvorItA:Abyssium_Sword')),
          EquipmentSlot.weapon,
        )
        .$1,
    skillStates: const {
      Skill.hitpoints: maxed,
      Skill.attack: maxed,
      Skill.strength: maxed,
      Skill.defence: maxed,
    },
    // The Blighted Moth's area (Blighted Marsh) opens after the first
    // depth, in the Abyssal realm that Into the Abyss opens.
    dungeonCompletions: {if (unlocked) intoTheAbyss: 1, depth1: 1},
  );

  group('data (corruption.js)', () {
    test('loads the corruptions and the skill', () {
      final data = abyss.corruption;
      expect(data.rows, hasLength(23));
      final first = data.rowFor(corruption0)!;
      expect(first.startsUnlocked, isTrue);
      expect(data.rowFor(corruption1)!.minMonsterLevel, 10000);
      expect(data.unlockRequirements, isNotEmpty);
      expect(data.lockedSkillApplicators, hasLength(1));
      expect(data.unlockedSkillApplicators, hasLength(2));
      expect(abyss.skills, contains(Skill.corruption));
      expect(Skill.corruption.hasLevel, isFalse);
    });

    test('monsters have Corruption levels', () {
      final levels = abyss.combat.monsterById(moth).levels;
      expect(levels.corruption, 10);
      expect(MonsterLevels.fromJson(levels.toJson()).corruption, 10);
    });

    test('without Into the Abyss there is no Corruption', () async {
      final base = await loadCachedRegistries();
      expect(base.skills, isNot(contains(Skill.corruption)));
      expect(base.corruption.rows, isEmpty);
      expect(GlobalState.test(base).corruptionApplicators, isEmpty);
    });
  });

  test('completing Into the Abyss unlocks the skill '
      '(Corruption unlockRequirements)', () {
    final locked = player(unlocked: false);
    expect(locked.isCorruptionUnlocked, isFalse);
    expect(locked.isSkillUnlocked(Skill.corruption), isFalse);
    expect(locked.corruptionApplicators, hasLength(1));
    final unlocked = player();
    expect(unlocked.isCorruptionUnlocked, isTrue);
    expect(unlocked.corruptionApplicators, hasLength(2));
  });

  group('drawing corruptions (CorruptionEffectTable.getApplicators)', () {
    test('the player only gets unlocked corruptions', () {
      final drawn = abyss.corruption.draw(
        3,
        unlocked: const {},
        random: _Fixed(0),
      );
      expect(drawn, [corruption0]);
    });

    test('a monster may roll a locked corruption its level allows', () {
      // A roll of 0 is under the 20% new-corruption chance.
      final drawn = abyss.corruption.draw(
        1,
        unlocked: const {},
        random: _Fixed(0),
        monsterLevel: 10000,
      );
      final row = abyss.corruption.rowFor(drawn.single)!;
      expect(row.startsUnlocked, isFalse);
      expect(row.minMonsterLevel, lessThanOrEqualTo(10000));
      // A roll over 20% takes an unlocked one.
      expect(
        abyss.corruption.draw(
          1,
          unlocked: const {},
          random: _Fixed(0.5),
          monsterLevel: 10000,
        ),
        [corruption0],
      );
    });

    test('unlocked corruptions are drawn like starting ones', () {
      final drawn = abyss.corruption.draw(
        2,
        unlocked: {corruption1},
        random: _Fixed(0.5),
      );
      expect(drawn.toSet(), {corruption0, corruption1});
    });
  });

  test('a monster with a Corruption level corrupts itself as it hits '
      '(CorruptionCounter, ApplyCorruption)', () {
    final monster = abyss.combat.monsterById(moth);
    final builder = StateUpdateBuilder(
      player().startAction(monster, random: Random(0)),
    );
    var corrupted = false;
    for (var i = 0; i < 60 && !corrupted; i++) {
      consumeTicks(builder, 10, random: Random(i));
      final effects = builder.state.combatProgress?.effects.monster.effects;
      corrupted = effects?.any((e) => e.effectId == corruption0) ?? false;
    }
    expect(corrupted, isTrue);
  });

  group('killing a corrupted monster', () {
    /// [state] fighting the Blighted Moth (or, with [inIntoTheAbyss], the
    /// Into the Abyss dungeon's first monster) at 1 HP, carrying [effects].
    StateUpdateBuilder nearlyDead(
      GlobalState state,
      List<MelvorId> effects, {
      bool inIntoTheAbyss = false,
    }) {
      final builder = StateUpdateBuilder(
        inIntoTheAbyss
            ? state.startDungeon(
                abyss.combat.dungeons.byId(intoTheAbyss),
                random: Random(0),
              )
            : state.startAction(
                abyss.combat.monsterById(moth),
                random: Random(0),
              ),
      );
      consumeTicks(
        builder,
        builder.state.combatProgress!.spawnTicksRemaining!,
        random: Random(0),
      );
      final combat = builder.state.combatProgress!;
      builder.updateCombatProgress(
        combat.copyWith(
          monsterHp: 1,
          effects: CombatEffectsState(
            monster: CombatantEffects([
              for (final id in effects)
                ActiveEffect(effectId: id, source: CombatSide.monster),
            ]),
          ),
        ),
      );
      return builder;
    }

    /// The player's next attack, which always hits, kills the monster.
    void killIt(StateUpdateBuilder builder) {
      consumeTicks(
        builder,
        builder.state.combatProgress!.playerAttackTicksRemaining,
        random: _Fixed(0),
      );
      expect(builder.state.combatProgress!.monsterHp, isNot(1));
    }

    test('attacking it rolls the Corruption pet '
        '(Player.rewardXPAndPetsForDamage)', () {
      const pet = MelvorId('melvorItA:Corruption');
      final corrupted = nearlyDead(player(), [corruption0]);
      killIt(corrupted);
      expect(corrupted.state.unlockedPets, contains(pet));
      final plain = nearlyDead(player(), const []);
      killIt(plain);
      expect(plain.state.unlockedPets, isNot(contains(pet)));
    });

    test('trains Corruption (CombatManager.rewardForEnemyDeath)', () {
      final builder = nearlyDead(player(), [corruption0]);
      killIt(builder);
      // floor(400 + 12410 * 10 / 25).
      expect(builder.state.skillState(Skill.corruption).abyssalXp, 5364);
    });

    test('trains nothing while Corruption is locked (Skill.addAbyssalXP)', () {
      // Into the Abyss's own monsters (Corruption level 1) are fought
      // before completing it unlocks Corruption.
      final ready = player(unlocked: false).copyWith(
        dungeonCompletions: {
          const MelvorId('melvorItA:The_Abyssal_Approach'): 1,
        },
      );
      final builder = nearlyDead(ready, [corruption0], inIntoTheAbyss: true);
      killIt(builder);
      expect(builder.state.skillState(Skill.corruption).abyssalXp, 0);
    });

    test('an uncorrupted monster trains nothing', () {
      final builder = nearlyDead(player(), []);
      killIt(builder);
      expect(builder.state.skillState(Skill.corruption).abyssalXp, 0);
    });

    test('unlocks the locked corruptions it carried '
        '(CorruptionEffectTable.onEffectRemoval)', () {
      final builder = nearlyDead(player(), [corruption0, corruption1]);
      killIt(builder);
      expect(builder.state.unlockedCorruptions, {corruption1});
    });
  });

  test('unlocked corruptions are saved', () {
    final state = player().copyWith(unlockedCorruptions: {corruption1});
    final loaded = GlobalState.fromJson(abyss, state.toJson());
    expect(loaded.unlockedCorruptions, {corruption1});
    expect(player().toJson().containsKey('unlockedCorruptions'), isFalse);
  });
}
