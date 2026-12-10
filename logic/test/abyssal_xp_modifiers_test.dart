import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// The modifiers on a recipe's own XP and abyssal XP that depend on what it
/// makes, and Woodcutting's abyssal XP shared with Firemaking.
void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  T actionNamed<T extends SkillAction>(Skill skill, String id) =>
      abyss.actionById(ActionId(skill.id, MelvorId(id))) as T;

  XpPerAction xpFor(SkillAction action, Equipment equipment) {
    final state = GlobalState.test(abyss, equipment: equipment);
    final modifiers = state.createActionModifierProvider(
      action,
      conditionContext: ConditionContext.empty,
      consumesOnType: null,
    );
    return xpPerAction(state, action, modifiers);
  }

  // Melvor (runecrafting.js, Runecrafting.isMakingRunes): a recipe makes
  // runes when it is in the Runes subcategory, which every rune recipe is,
  // Melvor's and abyssal.
  group('makesRunes', () {
    test('every rune recipe, not only elemental and combination runes', () {
      for (final id in [
        'melvorF:Air_Rune',
        'melvorF:Mind_Rune',
        'melvorF:Mist_Rune',
        'melvorItA:Abyss_Rune',
      ]) {
        expect(
          actionNamed<RunecraftingAction>(Skill.runecrafting, id).makesRunes,
          isTrue,
          reason: id,
        );
      }
    });

    test('not staves or gear', () {
      for (final id in ['melvorF:Staff_of_Air', 'melvorItA:Abyssal_Staff']) {
        expect(
          actionNamed<RunecraftingAction>(Skill.runecrafting, id).makesRunes,
          isFalse,
          reason: id,
        );
      }
    });
  });

  // Melvor (Runecrafting.actionXP): runecraftingBaseXPForRunes scales the
  // base XP of any rune, Mind and Body included.
  test('runecraftingBaseXPForRunes raises a Mind Rune too', () {
    final mindRune = actionNamed<RunecraftingAction>(
      Skill.runecrafting,
      'melvorF:Mind_Rune',
    );
    final base = xpFor(mindRune, const Equipment.empty()).xp;
    final boosted = xpFor(
      mindRune,
      ringWithModifier('runecraftingBaseXPForRunes', 100),
    ).xp;
    expect(boosted, base * 2);
  });

  // Melvor (Runecrafting.actionAbyssalXP): runecraftingBaseAXPForRunes scales
  // an abyssal rune's base abyssal XP, before the abyssal XP modifiers.
  group('runecraftingBaseAXPForRunes', () {
    test('raises the abyssal XP of an abyssal rune', () {
      final abyssRune = actionNamed<RunecraftingAction>(
        Skill.runecrafting,
        'melvorItA:Abyss_Rune',
      );
      expect(xpFor(abyssRune, const Equipment.empty()).abyssalXp, 664);
      expect(
        xpFor(
          abyssRune,
          ringWithModifier('runecraftingBaseAXPForRunes', 25),
        ).abyssalXp,
        830,
      );
    });

    // Skill.modifyAbyssalXP multiplies without rounding: +3% of 664 is
    // 683.92, not 684.
    test('keeps a fractional abyssal XP modifier', () {
      final abyssRune = actionNamed<RunecraftingAction>(
        Skill.runecrafting,
        'melvorItA:Abyss_Rune',
      );
      expect(
        xpFor(abyssRune, ringWithModifier('abyssalSkillXP', 3)).abyssalXp,
        closeTo(664 * 1.03, 1e-9),
      );
    });

    test('leaves an abyssal staff alone', () {
      final staff = actionNamed<RunecraftingAction>(
        Skill.runecrafting,
        'melvorItA:Abyssal_Staff',
      );
      expect(
        xpFor(
          staff,
          ringWithModifier('runecraftingBaseAXPForRunes', 25),
        ).abyssalXp,
        xpFor(staff, const Equipment.empty()).abyssalXp,
      );
    });
  });

  // Melvor (woodcutting.js, Woodcutting.actionRewards): Firemaking gains
  // woodcuttingAXPAddedAsFiremakingAXP percent of a tree's base abyssal XP.
  group('woodcuttingAXPAddedAsFiremakingAXP', () {
    /// Cuts [tree] once wearing [equipment]; returns the state after.
    GlobalState cutOnce(SkillAction tree, Equipment equipment) {
      final level99 = SkillState(xp: startXpForLevel(99), masteryPoolXp: 0);
      var state = GlobalState.test(
        abyss,
        equipment: equipment,
        skillStates: {Skill.woodcutting: level99, Skill.firemaking: level99},
        dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
      );
      final random = Random(0);
      state = state.startAction(tree, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(
        builder,
        ticksFromDuration(tree.maxDuration),
        random: random,
      );
      return builder.build();
    }

    test('gives Firemaking that share of an abyssal tree', () {
      final abyssia = actionNamed<SkillAction>(
        Skill.woodcutting,
        'melvorItA:Abyssia',
      );
      expect(abyssia.placement.abyssalXp, 1204);
      final state = cutOnce(
        abyssia,
        ringWithModifier('woodcuttingAXPAddedAsFiremakingAXP', 10),
      );
      expect(state.skillState(Skill.woodcutting).abyssalXp, greaterThan(0));
      // 10% of 1204 is 120.4, kept fractional (Skill.addAbyssalXP).
      expect(
        state.skillState(Skill.firemaking).abyssalXp,
        closeTo(120.4, 1e-9),
      );
    });

    test('nothing without the modifier', () {
      final abyssia = actionNamed<SkillAction>(
        Skill.woodcutting,
        'melvorItA:Abyssia',
      );
      final state = cutOnce(abyssia, const Equipment.empty());
      expect(state.skillState(Skill.firemaking).abyssalXp, 0);
    });
  });
}
