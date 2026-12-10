import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  SpellRegistry spells() => testRegistries.spells;

  group('SpellRegistry from base game data', () {
    test('loads the Standard and Ancient spellbooks', () {
      expect(spells().spellbooks.map((b) => b.id), [
        const MelvorId('melvorD:Standard'),
        const MelvorId('melvorF:Ancient'),
      ]);
      final standard = spells().spellbook(const MelvorId('melvorD:Standard'))!;
      expect(standard.allowCurses, isTrue);
      expect(standard.allowAuras, isTrue);
      expect(standard.allowDamageModifiers, isTrue);

      // Ancient Magicks allows no curses and ignores damage bonuses, but
      // doesn't forbid auras (AttackSpellbook defaults allowAuroras to true).
      final ancient = spells().spellbook(const MelvorId('melvorF:Ancient'))!;
      expect(ancient.allowCurses, isFalse);
      expect(ancient.allowAuras, isTrue);
      expect(ancient.allowDamageModifiers, isFalse);
    });

    test('has 29 attack spells, 14 curses and 12 auras', () {
      expect(spells().attackSpells, hasLength(29));
      expect(spells().curses, hasLength(14));
      expect(spells().auras, hasLength(12));
    });

    test('orders each book by level, folding in later data files', () {
      final standard = spells().spellbook(const MelvorId('melvorD:Standard'))!;
      final book = spells().attackSpellsIn(standard);
      expect(book, hasLength(22));
      expect(book.first.id, const MelvorId('melvorD:WindStrike'));
      final levels = book.map((s) => s.level).toList();
      expect(levels, [...levels]..sort());
      // Nature's Call comes from melvorFull but belongs to Standard Magic.
      expect(
        book.map((s) => s.id),
        contains(const MelvorId('melvorF:NaturesCall')),
      );
    });

    test('parses attack spell runes, combination runes and max hit', () {
      final spell = spells().attackSpell(
        const MelvorId('melvorD:WaterStrike'),
      )!;
      expect(spell.name, 'Water Strike');
      expect(spell.level, 3);
      expect(spell.maxHit, 4.5);
      expect(spell.spellbookId, const MelvorId('melvorD:Standard'));
      expect(spell.runes, {
        const MelvorId('melvorD:Air_Rune'): 1,
        const MelvorId('melvorD:Mind_Rune'): 1,
        const MelvorId('melvorD:Water_Rune'): 1,
      });
      expect(spell.combinationRunes, isNotNull);
      expect(spell.baseRuneCost(useCombinationRunes: true), {
        const MelvorId('melvorD:Mist_Rune'): 1,
        const MelvorId('melvorD:Mind_Rune'): 1,
      });
      expect(spell.baseRuneCost(useCombinationRunes: false), spell.runes);
    });

    test('a spell without combination runes ignores the preference', () {
      final spell = spells().attackSpell(const MelvorId('melvorD:WindStrike'))!;
      expect(spell.combinationRunes, isNull);
      expect(spell.baseRuneCost(useCombinationRunes: true), spell.runes);
    });

    test('ancient spells need dungeon completions', () {
      final spell = spells().attackSpell(
        const MelvorId('melvorF:SlicingWinds'),
      )!;
      expect(spell.requirements, [
        const DungeonCompletionRequirement(
          dungeonId: MelvorId('melvorD:Volcanic_Cave'),
          count: 100,
        ),
      ]);
      expect(spells().spellbookOf(spell).id, const MelvorId('melvorF:Ancient'));
    });

    test("Nature's Call needs its staff equipped", () {
      final spell = spells().attackSpell(
        const MelvorId('melvorF:NaturesCall'),
      )!;
      expect(
        spell.requiredItemId,
        const MelvorId('melvorF:Natures_Call_Staff'),
      );
    });

    test('curses name the effect they apply', () {
      final curse = spells().curse(const MelvorId('melvorF:BlindingI'))!;
      expect(curse.level, 10);
      expect(curse.effectId, const MelvorId('melvorF:BlindingI'));
      expect(curse.runes, {
        const MelvorId('melvorD:Mind_Rune'): 2,
        const MelvorId('melvorD:Body_Rune'): 1,
      });
    });

    test('auras carry their modifiers and item requirements', () {
      final surge = spells().aura(const MelvorId('melvorF:SurgeI'))!;
      expect(surge.level, 15);
      expect(surge.modifiers.byName('flatAttackInterval')?.totalValue, -100);
      expect(surge.modifiers.byName('rangedEvasion')?.totalValue, 5);
      expect(surge.requiredItemId, isNull);

      final fury = spells().aura(const MelvorId('melvorF:FuryIII'))!;
      expect(fury.requiredItemId, const MelvorId('melvorD:Book_of_Eli'));
    });
  });

  group('AttackSpell.fromJson', () {
    test('an abyssal level keeps the spell locked', () {
      final spell = AttackSpell.fromJson(const {
        'id': 'AbyssalBlast',
        'name': 'Abyssal Blast',
        'level': 99,
        'abyssalLevel': 1,
        'maxHit': 62,
        'spellbook': 'melvorItA:Abyssal',
        'runesRequired': <dynamic>[],
      }, namespace: 'melvorItA');
      expect(spell.requirements.single, isA<UnsupportedRequirement>());
    });

    test('an unknown requirement type keeps the spell locked', () {
      final spell = AttackSpell.fromJson(const {
        'id': 'Test',
        'name': 'Test',
        'level': 1,
        'maxHit': 1,
        'spellbook': 'melvorD:Standard',
        'runesRequired': <dynamic>[],
        'requirements': [
          {'type': 'SomethingNew'},
        ],
      }, namespace: 'melvorD');
      expect(spell.requirements.single, isA<UnsupportedRequirement>());
    });
  });

  group('Archaic Magicks', () {
    late Registries herald;
    setUpAll(() async {
      herald = await loadCachedRegistries(
        expansions: {Expansion.throneOfTheHerald},
      );
    });

    test('forbids weapon specials; every spell has its own special, '
        'and combination runes', () {
      final book = herald.spells.spellbook(
        const MelvorId('melvorTotH:Archaic'),
      )!;
      expect(book.allowSpecialAttacks, isFalse);
      const standard = MelvorId('melvorD:Standard');
      expect(herald.spells.spellbook(standard)!.allowSpecialAttacks, isTrue);
      final spells = herald.spells.attackSpellsIn(book);
      expect(spells, hasLength(10));
      for (final spell in spells) {
        expect(spell.specialAttackId, isNotNull, reason: spell.name);
      }
      final pods = herald.spells.attackSpell(
        const MelvorId('melvorTotH:PoisonPods'),
      )!;
      expect(pods.categories, {const MelvorId('melvorTotH:Poison')});
      expect(pods.baseRuneCost(useCombinationRunes: true), {
        const MelvorId('melvorD:Mist_Rune'): 5,
        const MelvorId('melvorF:Mud_Rune'): 5,
        const MelvorId('melvorTotH:Archaic_Rune'): 5,
      });
    });

    test("a Poison wizard's hat makes Poison spells more accurate", () {
      final hat = herald.items.byId(
        const MelvorId('melvorTotH:Poison_Master_Wizard_Hat'),
      );
      final state = GlobalState.test(
        herald,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.helmet: hat},
        ),
      );
      final bonuses = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      num accuracy(String id) {
        final spell = herald.spells.attackSpell(MelvorId(id))!;
        return bonuses.actionModifier(
          'magicAccuracyRating',
          skillId: null,
          actionId: spell.id,
          categoryId: spell.spellbookId,
          subcategoryIds: spell.categories,
        );
      }

      expect(accuracy('melvorTotH:PoisonPods'), 5);
      expect(accuracy('melvorD:WindStrike'), 0);
    });
  });
}
