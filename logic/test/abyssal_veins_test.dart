import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's veins (rockTicking.js, astrology.js): abyssal ores find
/// abyssal gem veins (`Mining.rollForRandomAbyssalGemVein`), and studying
/// an abyssal constellation can locate a starfall that fills Abycite,
/// Mysticite and Echocite (`Astrology.rollForStarfall`).
void main() {
  late Registries abyss;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  MiningAction rock(String id) => abyss.mining.byId(MelvorId(id))!;

  int veinHp(GlobalState state, MiningAction rock) =>
      state.miningState.rockState(rock.id.localId).veinHp;

  group('abyssal gem veins', () {
    test('abyssal gem rocks are veins; abyssal ores find them', () {
      expect(
        {
          for (final vein in abyss.mining.abyssalGemVeins)
            vein.id.localId.localId: vein.abyssalGemVeinWeight,
        },
        {'Nightopal': 10, 'Shadowpearl': 6, 'Moonstone': 3, 'Voidheart': 1},
      );
      for (final vein in abyss.mining.abyssalGemVeins) {
        expect(vein.isVein, isTrue, reason: vein.name);
      }
      expect(rock('melvorItA:Abyssium_Ore').givesAbyssalGemVeins, isTrue);
      // AbyssalOre has no level gate, unlike gem veins.
      expect(rock('melvorItA:Abyssium_Ore').givesGemVeins, isFalse);
      expect(rock('melvorItA:Nightopal').givesAbyssalGemVeins, isFalse);
      expect(rock('melvorItA:Abyssal_Essence').givesAbyssalGemVeins, isFalse);
      expect(rock('melvorD:Copper_Ore').givesAbyssalGemVeins, isFalse);
    });

    test('chance is 200/375% raised by abyssalGemVeinChanceIncrease', () {
      expect(
        abyssalGemVeinChance(StubModifierProvider()),
        closeTo(0.5333, 1e-4),
      );
      expect(
        abyssalGemVeinChance(
          StubModifierProvider({'abyssalGemVeinChanceIncrease': 50}),
        ),
        closeTo(0.8, 1e-4),
      );
      // gemVeinChance does not raise it.
      expect(
        abyssalGemVeinChance(StubModifierProvider({'gemVeinChance': 100})),
        closeTo(0.5333, 1e-4),
      );
    });

    test('a found vein adds 3 to 20 HP to one abyssal gem vein', () {
      final abyssium = rock('melvorItA:Abyssium_Ore');
      final modifiers = StubModifierProvider({
        'abyssalGemVeinChanceIncrease': 1000000,
      });
      final random = Random(2);
      final seen = <int>{};
      for (var i = 0; i < 200; i++) {
        final builder = StateUpdateBuilder(GlobalState.test(abyss));
        rollForGemVein(builder, abyssium, modifiers, random);
        final found = [
          for (final vein in abyss.mining.abyssalGemVeins)
            veinHp(builder.state, vein),
        ].where((hp) => hp > 0).toList();
        expect(found, hasLength(1));
        expect(found.single, inInclusiveRange(3, 20));
        seen.add(found.single);
      }
      // Every size turns up: small 3-5, medium 6-10, large 11-20.
      expect(seen.any((hp) => hp <= 5), isTrue);
      expect(seen.any((hp) => hp >= 6 && hp <= 10), isTrue);
      expect(seen.any((hp) => hp >= 11), isTrue);
    });

    test('without the chance roll nothing is found', () {
      final builder = StateUpdateBuilder(GlobalState.test(abyss));
      rollForGemVein(
        builder,
        rock('melvorItA:Abyssium_Ore'),
        StubModifierProvider(),
        _FixedRandom(0.99),
      );
      expect(builder.state.miningState.rockStates, isEmpty);
    });
  });

  group('starfalls', () {
    AstrologyAction constellation({required bool canLocateStarfalls}) =>
        AstrologyAction(
          id: const ActionId(
            MelvorId('melvorD:Astrology'),
            MelvorId('test:Star'),
          ),
          name: 'Star',
          unlockLevel: 1,
          xp: 1,
          media: '',
          skillIds: const [],
          standardModifiers: const [],
          uniqueModifiers: const [],
          canLocateStarfalls: canLocateStarfalls,
        );

    test('only abyssal constellations locate starfalls', () {
      // Into the Abyss's constellations set canLocateStarfalls (and clear
      // canLocateMeteorites); AstrologyRecipe defaults it to false. They
      // load once Astrology reads realms (#566).
      final parsed = AstrologyAction.fromJson(const {
        'id': 'Star',
        'name': 'Star',
        'level': 1,
        'baseExperience': 1,
        'media': '',
        'canLocateMeteorites': false,
        'canLocateStarfalls': true,
      }, namespace: 'melvorItA');
      expect(parsed.canLocateStarfalls, isTrue);
      expect(parsed.canLocateMeteorites, isFalse);
      expect(
        testRegistries.astrology.actions.any((c) => c.canLocateStarfalls),
        isFalse,
      );
    });

    test('chance is 0.1% plus starFallChance', () {
      final star = constellation(canLocateStarfalls: true);
      expect(starfallChance(star, StubModifierProvider()), 0.1);
      expect(
        starfallChance(star, StubModifierProvider({'starFallChance': 0.025})),
        closeTo(0.125, 1e-9),
      );
      expect(
        starfallChance(
          constellation(canLocateStarfalls: false),
          StubModifierProvider({'starFallChance': 1}),
        ),
        0,
      );
    });

    // Mining.addAbyciteVein / addMysticiteVein / addEchociteVein: one size
    // for the whole starfall, large at 0.875+, medium at 0.625+.
    test('a starfall fills Abycite, Mysticite and Echocite by size', () {
      final abycite = rock('melvorItA:Abycite');
      final mysticite = rock('melvorItA:Mysticite');
      final echocite = rock('melvorItA:Echocite');
      for (final vein in [abycite, mysticite, echocite]) {
        expect(vein.isVein, isTrue, reason: vein.name);
      }

      List<int> starfall(double size) {
        final builder = StateUpdateBuilder(GlobalState.test(abyss));
        // The chance roll (0) succeeds, then the size, then each HP roll
        // takes the bottom of its range.
        rollForStarfall(
          builder,
          constellation(canLocateStarfalls: true),
          StubModifierProvider(),
          _SequenceRandom([0, size]),
        );
        return [
          for (final vein in [abycite, mysticite, echocite])
            veinHp(builder.state, vein),
        ];
      }

      expect(starfall(0.9), [80, 30, 6]);
      expect(starfall(0.7), [40, 20, 4]);
      expect(starfall(0.1), [20, 10, 2]);
    });

    test('a failed roll locates nothing', () {
      final builder = StateUpdateBuilder(GlobalState.test(abyss));
      rollForStarfall(
        builder,
        constellation(canLocateStarfalls: true),
        StubModifierProvider(),
        _FixedRandom(0.5),
      );
      expect(builder.state.miningState.rockStates, isEmpty);
    });

    test('without Into the Abyss there are no starfall rocks', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollForStarfall(
        builder,
        constellation(canLocateStarfalls: true),
        StubModifierProvider({'starFallChance': 100}),
        Random(0),
      );
      expect(builder.state.miningState.rockStates, isEmpty);
    });
  });
}

/// A Random whose nextDouble always returns [_value] and nextInt 0.
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

/// A Random whose nextDouble returns [_doubles] in turn, and nextInt 0.
class _SequenceRandom implements Random {
  _SequenceRandom(this._doubles);

  final List<double> _doubles;
  var _next = 0;

  @override
  double nextDouble() => _doubles[_next++];

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}
