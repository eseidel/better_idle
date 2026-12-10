import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/alt_magic_cast.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  AltMagicAction spell(String id) =>
      testRegistries.altMagic.byId(MelvorId(id))!;
  Item item(String id) => testItems.byId(MelvorId(id));

  const smithing99 = {
    Skill.smithing: SkillState(xp: 13034432, masteryPoolXp: 0),
  };

  /// A state holding ten casts' worth of everything [spell] costs, with
  /// [selected] picked for it.
  GlobalState ready(
    AltMagicAction spell, {
    String? selected,
    Map<Skill, SkillState> skillStates = const {},
  }) {
    // High enough for every spell, so only the spell's costs are tested.
    var state = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.magic: SkillState(xp: startXpForLevel(120), masteryPoolXp: 0),
        ...skillStates,
      },
    );
    if (selected != null) {
      state = state.selectAltMagicItem(spell, MelvorId(selected));
    }
    return state.copyWith(
      inventory: Inventory.fromItems(testItems, [
        for (final cost in state.effectiveInputs(spell).entries)
          ItemStack(testItems.byId(cost.key), count: cost.value * 10),
      ]),
    );
  }

  /// Casts [spell] once; a roll of [roll] decides every chance.
  GlobalState cast(GlobalState state, AltMagicAction spell, {double? roll}) {
    final builder = StateUpdateBuilder(state);
    completeAction(
      builder,
      spell,
      random: roll == null ? Random(0) : FixedRandom(roll),
    );
    return builder.build();
  }

  int count(GlobalState state, String id) =>
      state.inventory.countOfItem(item(id));

  // Melvor's Magic skill is the AltMagic class (altMagic.js): spells add to
  // the same XP as combat Magic and unlock by Magic level.
  group('spells train Magic', () {
    test('a cast adds its XP to Magic', () {
      final alchemy = spell('melvorF:ItemAlchemyI');
      final state = ready(alchemy, selected: 'melvorD:Oak_Logs');
      final after = cast(state, alchemy, roll: 0.99);
      expect(
        after.skillState(Skill.magic).xp - state.skillState(Skill.magic).xp,
        closeTo(alchemy.xp, 1e-9),
      );
      expect(after.skillStates.containsKey(Skill.altMagic), isFalse);
      expect(
        after.skillState(Skill.altMagic).xp,
        after.skillState(Skill.magic).xp,
      );
      // Alt. Magic has no mastery (AltMagic.hasMastery is false).
      expect(after.actionState(alchemy.id).masteryXp, 0);
    });

    test('spells unlock by Magic level', () {
      final alchemy = spell('melvorF:ItemAlchemyII');
      final low = GlobalState.test(testRegistries);
      expect(
        low.unmetLevelRequirement(alchemy),
        'Need Magic level ${alchemy.unlockLevel}',
      );
      final trained = GlobalState.test(
        testRegistries,
        skillStates: {
          Skill.magic: SkillState(
            xp: startXpForLevel(alchemy.unlockLevel),
            masteryPoolXp: 0,
          ),
        },
      );
      expect(trained.unmetLevelRequirement(alchemy), isNull);
    });

    // AltMagic.getXPModifier: skillXP scoped to Magic, plus altMagicSkillXP
    // and nonCombatSkillXP while not in combat.
    test("Magic's skillXP and altMagicSkillXP both apply", () {
      final alchemy = spell('melvorF:ItemAlchemyI');
      final state = ready(alchemy, selected: 'melvorD:Oak_Logs').copyWith(
        equipment: ringWithModifiers([
          ModifierData(
            name: 'skillXP',
            entries: [
              ModifierEntry(
                value: 10,
                scope: ModifierScope(skillId: Skill.magic.id),
              ),
            ],
          ),
          const ModifierData(
            name: 'altMagicSkillXP',
            entries: [ModifierEntry(value: 20)],
          ),
          const ModifierData(
            name: 'nonCombatSkillXP',
            entries: [ModifierEntry(value: 5)],
          ),
        ]),
      );
      final after = cast(state, alchemy, roll: 0.99);
      expect(
        after.skillState(Skill.magic).xp - state.skillState(Skill.magic).xp,
        closeTo(alchemy.xp * 1.35, 1e-9),
      );
    });
  });

  // Skill.getAbyssalXPModifier: AltMagic.isCombat is true, so an abyssal
  // spell gets abyssalCombatSkillXP like combat Magic.
  test('abyssal spells get abyssalCombatSkillXP', () {
    final modifiers = StubModifierProvider({
      'abyssalSkillXP': 10,
      'abyssalCombatSkillXP': 5,
    });
    expect(abyssalXpModifierPercent(modifiers, Skill.altMagic), 15);
    expect(abyssalXpModifierPercent(modifiers, Skill.magic), 15);
    expect(abyssalXpModifierPercent(modifiers, Skill.smithing), 10);
  });

  // altMagic.js getCurrentRecipeCosts and actionRewards.
  group('Item Alchemy', () {
    test('turns the picked item into GP', () {
      final alchemy = spell('melvorF:ItemAlchemyI');
      final oak = item('melvorD:Oak_Logs');
      final before = ready(alchemy, selected: 'melvorD:Oak_Logs');
      final after = cast(before, alchemy, roll: 0.99);
      expect(
        count(after, 'melvorD:Oak_Logs'),
        count(before, oak.id.fullId) - 1,
      );
      // getAlchemyGP: the sale price times the ratio, at least 1.
      expect(after.gp, max(1, (oak.sellsFor * 0.4).floor()));
    });

    test('gpFromItemAlchemy raises the ratio', () {
      final alchemy = spell('melvorF:ItemAlchemyII');
      final bar = item('melvorD:Mithril_Bar');
      final modifiers = StubModifierProvider({'gpFromItemAlchemy': 0.5});
      expect(
        altMagicAlchemyGp(bar, alchemy, modifiers),
        (bar.sellsFor * 1.5).floor(),
      );
    });

    test('needs an item picked first', () {
      final alchemy = spell('melvorF:ItemAlchemyI');
      expect(ready(alchemy).cannotStartReason(alchemy), 'Select an item');
    });

    // AltMagic.getSpellItemSelection: only items that sell for the spell's
    // specialCost currency (GP for Item Alchemy) can be picked.
    test('takes only items that sell for GP', () async {
      final abyss = await loadCachedRegistries(
        expansions: {Expansion.intoTheAbyss},
      );
      final alchemy = abyss.altMagic.byId(
        const MelvorId('melvorF:ItemAlchemyI'),
      )!;
      expect(alchemy.costCurrency, Currency.gp);
      final state = GlobalState.test(abyss);
      const biter = MelvorId('melvorItA:Raw_Crimson_Biter');
      expect(
        state.altMagicPickProblem(alchemy, biter),
        'Raw Crimson Biter does not sell for GP',
      );
      expect(
        state.altMagicPickProblem(alchemy, const MelvorId('melvorD:Oak_Logs')),
        isNull,
      );
    });
  });

  group('Superheat', () {
    test('smelts the picked bar from its ores and coal', () {
      final superheat = spell('melvorF:SuperheatII');
      final state = ready(
        superheat,
        selected: 'melvorD:Steel_Bar',
        skillStates: smithing99,
      );
      final recipe = testRegistries.smithing.barRecipe(
        const MelvorId('melvorD:Steel_Bar'),
      )!;
      expect(state.altMagicItemCosts(superheat), recipe.recipe.inputs);
      expect(state.cannotStartReason(superheat), isNull);
      // Superheat II makes two bars a cast.
      expect(count(cast(state, superheat, roll: 0.99), 'melvorD:Steel_Bar'), 2);
    });

    test('Superheat IV needs no coal', () {
      final superheat = spell('melvorF:SuperheatIV');
      final state = GlobalState.test(
        testRegistries,
      ).selectAltMagicItem(superheat, const MelvorId('melvorD:Steel_Bar'));
      expect(
        state.altMagicItemCosts(superheat).keys,
        isNot(contains(smithingCoalId)),
      );
    });

    test("needs the bar's Smithing level", () {
      final superheat = spell('melvorF:SuperheatI');
      final state = ready(superheat, selected: 'melvorD:Steel_Bar');
      expect(state.cannotStartReason(superheat), startsWith('Need Smithing'));
    });
  });

  test('Bone Offering makes three bones from runes alone', () {
    final offering = spell('melvorF:BoneOffering');
    final state = ready(offering);
    expect(state.cannotStartReason(offering), isNull);
    expect(count(cast(state, offering, roll: 0.99), 'melvorD:Bones'), 3);
  });

  test('Holy Invocation consumes its fixed urn', () {
    final invocation = spell('melvorF:HolyInvocationI');
    final before = ready(invocation);
    expect(count(before, 'melvorF:Small_Urn'), 10);
    final after = cast(before, invocation, roll: 0.99);
    expect(count(after, 'melvorF:Small_Urn'), 9);
    expect(count(after, 'melvorF:Small_Urn_Enchanted'), 1);
  });

  group('Rags to Riches I', () {
    test('turns junk into a gem', () {
      final rags = spell('melvorF:RagstoRichesI');
      final junk = testRegistries.drops.fishingJunk!.entries.first.itemID;
      final state = ready(rags, selected: junk.fullId);
      expect(state.cannotStartReason(rags), isNull);
      final after = cast(state, rags, roll: 0.99);
      expect(after.inventory.countOfItem(testItems.byId(junk)), 9);
      final gems = testRegistries.drops.randomGems as DropTable;
      expect(
        gems.entries.any(
          (gem) => after.inventory.countOfItem(testItems.byId(gem.itemID)) > 0,
        ),
        isTrue,
      );
    });

    test('refuses an item that is not junk', () {
      final rags = spell('melvorF:RagstoRichesI');
      final state = ready(rags, selected: 'melvorD:Oak_Logs');
      expect(state.cannotStartReason(rags), 'Oak Logs is not junk');
    });
  });

  // Throne of the Herald spells (altMagic.js actionRewards).
  group('expansion spells', () {
    late Registries base;
    setUpAll(() async {
      base = testRegistries;
      testRegistries = await loadCachedRegistries(
        expansions: {Expansion.throneOfTheHerald},
      );
    });
    tearDownAll(() => testRegistries = base);

    test('Transmutation grants XP for 3% of the gem value', () {
      final transmutation = spell('melvorTotH:Transmutation');
      final onyx = item('melvorTotH:Onyx');
      final state = ready(transmutation, selected: 'melvorTotH:Onyx');
      expect(state.cannotStartReason(transmutation), isNull);
      final after = cast(state, transmutation, roll: 0.99);
      expect(
        after.skillState(Skill.magic).xp - state.skillState(Skill.magic).xp,
        (transmutation.xp + onyx.sellsFor * 0.03).round(),
      );
      expect(count(after, 'melvorTotH:Onyx'), 9);
    });

    test('Fragmentation pays shards worth four times the gem', () {
      final fragmentation = spell('melvorTotH:Fragmentation');
      final onyx = item('melvorTotH:Onyx');
      final after = cast(
        ready(fragmentation, selected: 'melvorTotH:Onyx'),
        fragmentation,
        roll: 0.99,
      );
      final shards = testRegistries.altMagic.randomShards!.entries
          .map((entry) => testItems.byId(entry.itemID))
          .where((shard) => after.inventory.countOfItem(shard) > 0)
          .toList();
      expect(shards, hasLength(1));
      expect(
        after.inventory.countOfItem(shards.single),
        max(1, 4 * onyx.sellsFor ~/ shards.single.sellsFor),
      );
    });

    test('Embellish turns 500 cooked food into its perfect version', () {
      final embellish = spell('melvorTotH:Embellish');
      final recipe = testRegistries.cooking.actions.firstWhere(
        (recipe) => recipe.perfectCookId != null,
      );
      final state = ready(embellish, selected: recipe.productId.fullId);
      expect(state.altMagicItemCosts(embellish)[recipe.productId], 500);
      final after = cast(state, embellish, roll: 0.99);
      expect(
        after.inventory.countOfItem(testItems.byId(recipe.perfectCookId!)),
        embellish.productionRatio.round(),
      );
    });

    test('Embellish refuses food nobody cooks', () {
      final embellish = spell('melvorTotH:Embellish');
      final state = ready(embellish, selected: 'melvorD:Oak_Logs');
      expect(state.cannotStartReason(embellish), 'Oak Logs is not cooked food');
    });
  });

  // AltMagic.getPreservationChance is always 0; only runes can be kept.
  test('never preserves the converted item', () {
    final alchemy = spell('melvorF:ItemAlchemyI');
    final state = ready(
      alchemy,
      selected: 'melvorD:Oak_Logs',
    ).copyWith(equipment: ringWithModifier('skillPreservationChance', 100));
    expect(count(cast(state, alchemy, roll: 0), 'melvorD:Oak_Logs'), 9);
  });

  test('rune preservation keeps the runes but not the item', () {
    final alchemy = spell('melvorF:ItemAlchemyI');
    final state = ready(alchemy, selected: 'melvorD:Oak_Logs').copyWith(
      equipment: ringWithModifier('altMagicRunePreservationChance', 80),
    );
    final runes = state.runeCost(
      alchemy,
      state.createActionModifierProvider(
        alchemy,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      ),
    );
    final after = cast(state, alchemy, roll: 0);
    expect(count(after, 'melvorD:Oak_Logs'), 9);
    for (final rune in runes.entries) {
      expect(count(after, rune.key.fullId), rune.value * 10);
    }
  });

  test('the selection survives a save', () {
    final alchemy = spell('melvorF:ItemAlchemyI');
    final state = GlobalState.test(
      testRegistries,
    ).selectAltMagicItem(alchemy, const MelvorId('melvorD:Oak_Logs'));
    final json = state.actionState(alchemy.id).toJson();
    expect(
      ActionState.fromJson(json).selectedItemId,
      const MelvorId('melvorD:Oak_Logs'),
    );
  });
}
