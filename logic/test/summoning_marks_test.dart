import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late SummoningAction ent;
  late SummoningAction golbinThief;

  setUpAll(() async {
    await loadTestRegistries();
    ent = testRegistries.summoning.byId(const MelvorId('melvorF:Ent'))!;
    golbinThief = testRegistries.summoning.byId(
      const MelvorId('melvorF:GolbinThief'),
    )!;
  });

  const summoning99 = {
    Skill.summoning: SkillState(xp: 13034432, masteryPoolXp: 0),
  };

  // Melvor summoning.js rollForMark: no roll once the mark is at its
  // maxMarkLevel (61 marks).
  test('a familiar at the highest mark level finds no more marks', () {
    final state = GlobalState.test(
      testRegistries,
      skillStates: summoning99,
      summoning: const SummoningState.empty()
          .withMarks(ent.productId, 61)
          .withTabletCrafted(ent.productId),
    );
    final builder = StateUpdateBuilder(state);
    // A roll of 0 lands every chance.
    completeAction(
      builder,
      testRegistries.woodcutting.actions.first,
      random: FixedRandom(0),
    );
    expect(builder.state.summoning.marksFor(ent.productId), 61);
  });

  // Melvor summoning.js checkForPetMark: the Mark pet unlocks once every
  // base-game familiar reaches mark level 4 (31 marks).
  group('Mark pet', () {
    SummoningState allAt(int marks) {
      var summoning = const SummoningState.empty();
      for (final familiar in testRegistries.summoning.actions) {
        if (familiar.id.localId.namespace != 'melvorF') continue;
        summoning = summoning
            .withMarks(familiar.productId, marks)
            .withTabletCrafted(familiar.productId);
      }
      return summoning;
    }

    test('unlocks when the last familiar reaches level 4', () {
      final state = GlobalState.test(
        testRegistries,
        summoning: allAt(31).withMarks(ent.productId, -1),
      );
      expect(state.qualifiesForMarkPet, isFalse);
      final builder = StateUpdateBuilder(state)
        ..addSummoningMark(ent.productId);
      expect(builder.state.unlockedPets, contains(markPetId));
    });

    test('does not unlock while any familiar is below level 4', () {
      final state = GlobalState.test(testRegistries, summoning: allAt(30));
      final builder = StateUpdateBuilder(state)
        ..addSummoningMark(golbinThief.productId);
      expect(builder.state.unlockedPets, isNot(contains(markPetId)));
    });
  });

  // Melvor player.js rewardXPAndPetsForDamage: each skill a damaging attack
  // trains rolls for summoning marks (rollForSummoningMarks).
  test('a stab attack can find a Golbin Thief mark', () {
    final state = GlobalState.test(
      testRegistries,
      skillStates: summoning99,
    ).startAction(testRegistries.combatAction('Plant'), random: Random(0));
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, 300, random: FixedRandom(0));
    expect(builder.state.summoning.marksFor(golbinThief.productId), 1);
  });

  // Thieving.actionRewards calls addCommonRewards, which rolls marks, only
  // for a successful pickpocket.
  group('pickpocketing the Man', () {
    int marksAfterOneAttempt(Random random) {
      final man = testRegistries.thievingAction('Man');
      final state = GlobalState.test(
        testRegistries,
        skillStates: summoning99,
      ).startAction(man, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, ticksFromDuration(man.minDuration), random: random);
      final leprechaun = testRegistries.summoning.byId(
        const MelvorId('melvorF:Leprechaun'),
      )!;
      return builder.state.summoning.marksFor(leprechaun.productId);
    }

    test('a success can find a Leprechaun mark', () {
      expect(marksAfterOneAttempt(FixedRandom(0)), 1);
    });

    test('a failure finds none, even on a lucky roll', () {
      expect(marksAfterOneAttempt(_FailsFirstRoll()), 0);
    });
  });
}

/// Fails the first roll (the pickpocket), then rolls as low as possible.
class _FailsFirstRoll implements Random {
  var _first = true;

  @override
  double nextDouble() {
    if (!_first) return 0;
    _first = false;
    return 0.999;
  }

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}
