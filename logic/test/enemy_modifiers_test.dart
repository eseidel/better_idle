import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

ModifierData _modifier(String name, num value) => ModifierData(
  name: name,
  entries: [ModifierEntry(value: value)],
);

void main() {
  setUpAll(loadTestRegistries);

  group('EnemyModifiers', () {
    test('totals by name and drops zero totals', () {
      final modifiers = EnemyModifiers.sum([
        _modifier('flatResistance', -5),
        _modifier('flatResistance', -1),
        _modifier('evasion', -10),
        _modifier('evasion', 10),
      ]);
      expect(modifiers('flatResistance'), -6);
      expect(modifiers('evasion'), 0);
      expect(modifiers('maxHit'), 0);
    });

    test('equal sets are equal, so stats cache per set', () {
      final a = EnemyModifiers.sum([_modifier('evasion', -10)]);
      final b = EnemyModifiers.sum([_modifier('evasion', -10)]);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(EnemyModifiers.sum(const []), same(EnemyModifiers.none));
    });
  });

  // Enemy.computeModifiers (enemy.js) collects enemyModifiers from the
  // player's gear, pets, prayers and synergies;
  // Character.modifyResistance/modifyEvasion apply them to the enemy.
  group('GlobalState.enemyModifiers', () {
    num flatResistance(GlobalState state) =>
        state.enemyModifiers(ConditionContext.empty)('flatResistance');

    test('is empty with no sources', () {
      expect(
        GlobalState.test(testRegistries).enemyModifiers(ConditionContext.empty),
        EnemyModifiers.none,
      );
    });

    test('Battleheart lowers the enemy resistance', () {
      final state =
          GlobalState.test(
            testRegistries,
            skillStates: const {Skill.prayer: _maxed},
            prayer: const PrayerState(points: 100),
          ).togglePrayer(
            testRegistries.prayers.byId(const MelvorId('melvorF:Battleheart')),
          );
      expect(flatResistance(state), -5);
    });

    test('worn Ring of Power lowers the enemy resistance', () {
      final ring = testItems.byName('Ring of Power');
      final state = GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: ring},
        ),
      );
      expect(flatResistance(state), -5);
    });

    test('the Bone pet lowers the enemy resistance', () {
      final state = GlobalState.test(
        testRegistries,
        unlockedPets: {const MelvorId('melvorF:Bone')},
      );
      expect(flatResistance(state), -1);
    });

    test('are summed once per set of sources', () {
      final bone = GlobalState.test(
        testRegistries,
        unlockedPets: {const MelvorId('melvorF:Bone')},
        skillStates: const {Skill.prayer: _maxed},
        prayer: const PrayerState(points: 100),
      );
      final first = bone.enemyModifiers(ConditionContext.empty);
      expect(
        identical(bone.enemyModifiers(ConditionContext.empty), first),
        isTrue,
      );
      // A prayer turned on is a new set; turning it off finds the old one.
      final praying = bone.togglePrayer(
        testRegistries.prayers.byId(const MelvorId('melvorF:Battleheart')),
      );
      expect(flatResistance(praying), -6);
      expect(flatResistance(bone), -1);
    });
  });

  group('monster stats with enemy modifiers', () {
    test('lower a monster resistance and evasion', () {
      final monster = testRegistries.combat.monsters.firstWhere(
        (m) =>
            MonsterCombatStats.fromAction(
              m,
              numberMultiplier: 10,
            ).damageReduction >=
            0.1,
      );
      final base = MonsterCombatStats.fromAction(monster, numberMultiplier: 10);
      final modified = MonsterCombatStats.withEffects(
        monster,
        EffectContributions.none,
        fromPlayer: EnemyModifiers.sum([
          _modifier('flatResistance', -5),
          _modifier('evasion', -10),
        ]),
        numberMultiplier: 10,
      );
      expect(
        modified.damageReduction,
        closeTo(base.damageReduction - 0.05, 1e-9),
      );
      expect(modified.meleeEvasion, lessThan(base.meleeEvasion));
      // The same set reuses the cached stats.
      expect(
        MonsterCombatStats.withEffects(
          monster,
          EffectContributions.none,
          fromPlayer: EnemyModifiers.sum([
            _modifier('evasion', -10),
            _modifier('flatResistance', -5),
          ]),
          numberMultiplier: 10,
        ),
        same(modified),
      );
    });

    // Character.getEvasionModifiers (character.js).
    group('evasion', () {
      CombatAction monster({int resistance = 0}) => CombatAction(
        id: ActionId.test(Skill.combat, 'Evader $resistance'),
        name: 'Evader',
        levels: const MonsterLevels(
          hitpoints: 10,
          attack: 1,
          strength: 1,
          defense: 50,
          ranged: 1,
          magic: 1,
        ),
        attackType: AttackType.melee,
        attackSpeed: 2.4,
        lootChance: 0,
        minGpDrop: 0,
        maxGpDrop: 0,
        equipmentStats: EquipmentStats({'damageReduction': resistance}),
      );

      // (defence + 9) * (bonus + 64), times 1 + modifier / 100.
      int evasion(num percent) => (59 * 64 * (1 + percent / 100)).floor();

      test('evasionAgainst the opponent attack type applies in a fight '
          "(TotH's Wind Barrier)", () {
        final action = monster();
        final barrier = EnemyModifiers.sum([
          _modifier('evasionAgainstRanged', 60),
          _modifier('evasionAgainstMagic', 60),
        ]);
        MonsterCombatStats stats(CombatType? opponent) =>
            MonsterCombatStats.withEffects(
              action,
              EffectContributions.none,
              fromPlayer: barrier,
              opponent: opponent,
              numberMultiplier: 10,
            );
        for (final opponent in [CombatType.ranged, CombatType.magic]) {
          final against = stats(opponent);
          expect(against.meleeEvasion, evasion(60));
          expect(against.rangedEvasion, evasion(60));
          expect(
            against.magicEvasion,
            greaterThan(stats(CombatType.melee).magicEvasion),
          );
        }
        expect(stats(CombatType.melee).meleeEvasion, evasion(0));
        // Outside a fight there is no opponent.
        expect(stats(null).rangedEvasion, evasion(0));
      });

      test('evasionBasedOnResistance adds half the gear resistance times '
          'its value', () {
        final weakened = MonsterCombatStats.withEffects(
          monster(resistance: 21),
          EffectContributions.none,
          fromPlayer: EnemyModifiers.sum([
            _modifier('evasionBasedOnResistance', -1),
          ]),
          numberMultiplier: 10,
        );
        // floor(21 / 2 * -1) = -11.
        expect(weakened.meleeEvasion, evasion(-11));
        expect(weakened.rangedEvasion, evasion(-11));
      });
    });
  });
}
