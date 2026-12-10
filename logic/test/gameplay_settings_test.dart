import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  GlobalState withSetting(
    GlobalState state,
    GameplaySetting setting, {
    required bool value,
  }) => state.withGameplaySetting(setting, value: value);

  StateUpdateBuilder run(GlobalState state, int ticks, Random random) {
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, ticks, random: random);
    return builder;
  }

  group('GameplaySettings', () {
    test('every setting starts at its default', () {
      const settings = GameplaySettings();
      for (final setting in GameplaySetting.values) {
        expect(settings[setting], setting.defaultValue, reason: '$setting');
      }
      expect(settings.isDefault, isTrue);
    });

    test('stores only values that differ from the default', () {
      final off = const GameplaySettings().withValue(
        GameplaySetting.autoSlayer,
        value: false,
      );
      expect(off[GameplaySetting.autoSlayer], isFalse);
      expect(off.toJson(), {'autoSlayer': false});
      final back = off.withValue(GameplaySetting.autoSlayer, value: true);
      expect(back.isDefault, isTrue);
      expect(back, const GameplaySettings());
    });

    test('round-trips through the save and ignores unknown keys', () {
      final state = withSetting(
        GlobalState.test(testRegistries),
        GameplaySetting.continueThievingOnStun,
        value: false,
      );
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.settings, state.settings);
      expect(
        GameplaySettings.fromJson(const {'gone': true, 'autoSlayer': true}),
        const GameplaySettings(),
      );
    });
  });

  // Skill.addActionRewards (skill.js): an item that doesn't fit stops the
  // skill unless continueIfBankFull is on.
  group('continueIfBankFull', () {
    StateUpdateBuilder cutWithFullBank({required bool keepGoing}) {
      final fillers = [
        for (var i = 0; i < 20; i++)
          ItemStack(Item.test('Filler $i', gp: 1), count: 1),
      ];
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final state = withSetting(
        GlobalState.empty(testRegistries).copyWith(
          inventory: Inventory.fromItems(testRegistries.items, fillers),
        ),
        GameplaySetting.continueIfBankFull,
        value: keepGoing,
      ).startAction(tree, random: Random(0));
      expect(state.isInventoryFull, isTrue);
      return run(state, 90, Random(0));
    }

    test('off: the first dropped log stops woodcutting', () {
      final builder = cutWithFullBank(keepGoing: false);
      expect(builder.stopReason, ActionStopReason.inventoryFull);
      expect(builder.build().activeActivity, isNull);
    });

    test('on: woodcutting keeps going and the logs are lost', () {
      final builder = cutWithFullBank(keepGoing: true);
      expect(builder.stopReason, ActionStopReason.stillRunning);
      final state = builder.build();
      expect(state.activeActivity, isNotNull);
      expect(state.skillState(Skill.woodcutting).xp, greaterThan(10));
      final logs = testRegistries.items.byName('Normal Logs');
      expect(state.inventory.countOfItem(logs), 0);
      expect(builder.changes.droppedItems.counts[logs.id], greaterThan(1));
    });
  });

  // Thieving.stunned (thieving2.js): with continueThievingOnStun off, the
  // action stops once the stun wears off.
  group('continueThievingOnStun', () {
    const skills = {
      Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
      Skill.thieving: SkillState(xp: 13034431, masteryPoolXp: 0),
    };

    GlobalState thievingKing({required bool keepGoing}) {
      final king = testRegistries.thievingAction('King');
      final state = withSetting(
        GlobalState.test(testRegistries, skillStates: skills),
        GameplaySetting.continueThievingOnStun,
        value: keepGoing,
      );
      return state.startAction(king, random: Random(1));
    }

    test('off: a stun stops thieving when it ends', () {
      final builder = run(thievingKing(keepGoing: false), 300, Random(2));
      expect(builder.stopReason, ActionStopReason.stunned);
      final state = builder.build();
      expect(state.activeActivity, isNull);
      expect(state.isStunned, isFalse);
    });

    test('on: thieving starts again after a stun', () {
      final builder = run(thievingKing(keepGoing: true), 300, Random(2));
      expect(builder.stopReason, ActionStopReason.stillRunning);
      final state = builder.build();
      expect(state.activeActivity, isNotNull);
      expect(
        state.statistics.skillStat(Skill.thieving, SkillStat.failures),
        greaterThan(0),
      );
    });
  });

  // CombatManager.onEnemyDeath: a cleared dungeon restarts only with
  // autoRestartDungeon on, and Into the Mist never does.
  group('autoRestartDungeon', () {
    const highSkill = SkillState(xp: 13034431, masteryPoolXp: 0);
    const skills = {
      Skill.hitpoints: highSkill,
      Skill.attack: highSkill,
      Skill.strength: highSkill,
      Skill.defence: highSkill,
    };

    test('off: combat stops after the dungeon is cleared', () {
      final dungeon = testRegistries.combat.dungeons.byId(
        const MelvorId('melvorD:Chicken_Coop'),
      );
      var state = withSetting(
        GlobalState.test(testRegistries, skillStates: skills),
        GameplaySetting.autoRestartDungeon,
        value: false,
      );
      state = state.startDungeon(dungeon, random: Random(0));
      final builder = run(state, 10000, Random(42));
      expect(builder.stopReason, ActionStopReason.sequenceComplete);
      final after = builder.build();
      expect(after.dungeonCompletions[dungeon.id], 1);
      expect(after.activeActivity, isNull);
    });

    test('Into the Mist never restarts', () {
      const settings = GameplaySettings();
      expect(
        sequenceRestarts(settings, const MelvorId('melvorF:Into_the_Mist')),
        isFalse,
      );
      expect(
        sequenceRestarts(settings, const MelvorId('melvorD:Chicken_Coop')),
        isTrue,
      );
      expect(
        sequenceRestarts(
          settings.withValue(GameplaySetting.autoRestartDungeon, value: false),
          const MelvorId('melvorD:Chicken_Coop'),
        ),
        isFalse,
      );
    });
  });

  group('autoSlayer', () {
    test('off: a finished task rolls the next, but the fight stays', () {
      final category = testRegistries.slayer.taskCategories.all.firstWhere(
        (c) => c.name == 'Easy',
      );
      final autoSlayer = testRegistries.shop.all.firstWhere(
        (p) => p.contains.modifiers.modifiers.any(
          (m) => m.name == 'autoSlayerUnlocked',
        ),
      );
      const highSkill = SkillState(xp: 13034431, masteryPoolXp: 0);
      var state = withSetting(
        GlobalState.test(
          testRegistries,
          skillStates: const {
            Skill.hitpoints: highSkill,
            Skill.attack: highSkill,
            Skill.strength: highSkill,
            Skill.defence: highSkill,
          },
          currencies: {
            for (final cost in category.rollCost.costs)
              cost.currency: cost.amount * 10,
          },
          shop: ShopState(purchaseCounts: {autoSlayer.id: 1}),
        ),
        GameplaySetting.autoSlayer,
        value: false,
      );
      final random = Random(42);
      state = state.startSlayerTask(category: category, random: random);
      final monster = testRegistries.combat.monsterById(
        state.slayerTask!.monsterId,
      );
      state = state.startAction(monster, random: random);
      state = state.copyWith(
        slayerTask: state.slayerTask!.copyWith(killsRequired: 2),
      );
      var ticks = 0;
      while ((state.slayerTaskCompletions[category.id] ?? 0) == 0 &&
          ticks < 50000) {
        state = run(state, 1000, random).build();
        ticks += 1000;
      }
      expect(state.slayerTaskCompletions[category.id], 1);
      expect(state.slayerTask!.categoryId, category.id);
      expect(state.currentActionId, monster.id);
    });
  });
}
