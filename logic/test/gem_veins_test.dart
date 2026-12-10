import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/gem_veins.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_double] and nextInt [_int].
class _FixedRandom implements Random {
  _FixedRandom(this._double, [this._int = 0]);

  final double _double;
  final int _int;

  @override
  double nextDouble() => _double;

  @override
  int nextInt(int max) => min(_int, max - 1);

  @override
  bool nextBool() => false;
}

void main() {
  late MiningAction copper;
  late MiningAction corundumite;
  late MiningAction onyx;
  late MiningAction oricha;
  late MiningAction cerulean;

  // Gem rocks come from Throne of the Herald, abyssal ones from Into the
  // Abyss.
  late Registries registries;

  setUpAll(() async {
    registries = await loadCachedRegistries(
      expansions: Expansion.values.toSet(),
    );
    copper = registries.miningAction('Copper');
    corundumite = registries.miningAction('Corundumite');
    onyx = registries.miningAction('Onyx');
    oricha = registries.miningAction('Oricha');
    cerulean = registries.miningAction('Cerulean');
  });

  GlobalState miningState({Map<MelvorId, int> veinHp = const {}}) =>
      GlobalState.test(
        registries,
        skillStates: {
          Skill.mining: SkillState(xp: startXpForLevel(120), masteryPoolXp: 0),
        },
        miningState: MiningPersistentState(veinHp: veinHp),
      );

  group('data', () {
    test('the Throne of the Herald gem rocks are vein rocks', () {
      for (final rock in [onyx, oricha, cerulean]) {
        expect(rock.isVeinRock, isTrue, reason: rock.name);
      }
      expect(copper.isVeinRock, isFalse);
      // Melvor's data: gemVeinWeight 17, 2 and 1.
      expect([onyx, oricha, cerulean].map((r) => r.gemVeinWeight), [17, 2, 1]);
    });

    // Melvor: Mining.rollForRandomGemVein needs rock.level >= 100 and a
    // category with givesGemVeins (only Ore).
    test('only level 100+ ores roll for gem veins', () {
      expect(corundumite.rollsGemVeins, isTrue);
      expect(copper.rollsGemVeins, isFalse);
      expect(onyx.rollsGemVeins, isFalse, reason: 'Gem category');
    });

    test('abyssal ores roll for abyssal gem veins', () {
      final abyssium = registries.miningAction('Abyssium Ore');
      expect(abyssium.rollsAbyssalGemVeins, isTrue);
      expect(corundumite.rollsAbyssalGemVeins, isFalse);
      final voidheart = registries.miningAction('Voidheart');
      expect(voidheart.isVeinRock, isTrue);
      expect(voidheart.abyssalGemVeinWeight, 1);
    });
  });

  // Melvor: Mining.rollRandomHPForGemVein. The chance is
  // (200 / 375) * (1 + gemVeinChance / 100) percent; sizes are 5:2:1 with
  // ceil(random * 10) + 5, ceil(random * 15) + 10 and ceil(random * 40) + 20
  // HP.
  group('rollGemVeinHp', () {
    const chance = 200 / 375;

    test('finds a vein just under the base chance', () {
      final hp = rollGemVeinHp(
        _FixedRandom((chance - 0.01) / 100),
        chanceModifier: 0,
        hp: gemVeinHp,
      );
      expect(hp, 6);
    });

    test('finds nothing at the base chance', () {
      final hp = rollGemVeinHp(
        _FixedRandom(chance / 100),
        chanceModifier: 0,
        hp: gemVeinHp,
      );
      expect(hp, 0);
    });

    test('gemVeinChance scales the chance by percent', () {
      // +100% doubles the chance, so a roll at 1.5x the base succeeds.
      final hp = rollGemVeinHp(
        _FixedRandom(chance * 1.5 / 100),
        chanceModifier: 100,
        hp: gemVeinHp,
      );
      expect(hp, greaterThan(0));
    });

    test('sizes hold Melvor HP ranges', () {
      // Size roll 0-4 small, 5-6 medium, 7 large; the HP roll takes the
      // same fixed nextInt, clamped to the range.
      expect(
        rollGemVeinHp(_FixedRandom(0, 4), chanceModifier: 0, hp: gemVeinHp),
        6 + 4,
      );
      expect(
        rollGemVeinHp(_FixedRandom(0, 6), chanceModifier: 0, hp: gemVeinHp),
        11 + 6,
      );
      expect(
        rollGemVeinHp(_FixedRandom(0, 7), chanceModifier: 0, hp: gemVeinHp),
        21 + 7,
      );
      expect(
        rollGemVeinHp(
          _FixedRandom(0, 7),
          chanceModifier: 0,
          hp: abyssalGemVeinHp,
        ),
        11 + 7,
      );
    });

    test('every rolled HP is inside its size range', () {
      final random = Random(1);
      for (var i = 0; i < 2000; i++) {
        final hp = rollGemVeinHp(random, chanceModifier: 20000, hp: gemVeinHp);
        expect(hp, inInclusiveRange(6, 60));
      }
    });
  });

  test('a vein lands on rocks by gemVeinWeight', () {
    final random = Random(7);
    final counts = <MelvorId, int>{};
    for (var i = 0; i < 4000; i++) {
      final rock = registries.mining.pickGemVeinRock(random)!;
      counts.update(rock.id.localId, (c) => c + 1, ifAbsent: () => 1);
    }
    // 17:2:1 of 4000 is 3400, 400 and 200.
    expect(counts[onyx.id.localId], closeTo(3400, 150));
    expect(counts[oricha.id.localId], closeTo(400, 80));
    expect(counts[cerulean.id.localId], closeTo(200, 60));
  });

  group('mining', () {
    GlobalState mine(GlobalState state, MiningAction rock, Random random) {
      final started = state.startAction(rock, random: random);
      final builder = StateUpdateBuilder(started);
      consumeTicks(builder, 30, random: random);
      return builder.build();
    }

    test('mining a level 100 ore can find a gem vein', () {
      // Every chance roll succeeds and the weighted pick takes Onyx.
      final after = mine(miningState(), corundumite, _FixedRandom(0));
      expect(after.miningState.veinHpOf(onyx.id.localId), 6);
    });

    test('a failed roll finds nothing', () {
      final after = mine(miningState(), corundumite, _FixedRandom(0.99));
      expect(after.miningState.veinHp, isEmpty);
    });

    test('low level rocks never find gem veins', () {
      final after = mine(miningState(), copper, _FixedRandom(0));
      expect(after.miningState.veinHp, isEmpty);
    });

    test('an empty vein rock cannot be mined', () {
      final state = miningState();
      expect(state.miningRockCurrentHp(onyx), 0);
      expect(state.cannotStartReason(onyx), 'Onyx has no HP left');
    });

    test('each swing spends one vein HP and an empty vein stops', () {
      var state = miningState(veinHp: {onyx.id.localId: 2});
      expect(state.miningRockCurrentHp(onyx), 2);
      final random = _FixedRandom(0.99);
      state = state.startAction(onyx, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 200, random: random);
      state = builder.build();
      expect(state.miningState.veinHpOf(onyx.id.localId), 0);
      expect(state.activeActivity, isNull);
      expect(state.miningState.rockStates, isEmpty);
    });
  });

  test('vein HP round-trips through JSON', () {
    final mining = MiningPersistentState(veinHp: {const MelvorId('a:b'): 12});
    final json = mining.toJson();
    expect(
      MiningPersistentState.fromJson(json).veinHpOf(const MelvorId('a:b')),
      12,
    );
    expect(
      const MiningPersistentState().toJson().containsKey('veinHp'),
      isFalse,
    );
  });
}
