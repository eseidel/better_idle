import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Veins (rockTicking.js): Throne of the Herald's gem rocks and Meteorite
/// have no HP of their own (`fixedMaxHP`), only the HP found for them by
/// gem veins (`rollForRandomGemVein`) and Astrology's meteorites
/// (`Astrology.rollForMeteorite`, `Mining.addMeteoriteVein`).
void main() {
  late Registries throne;
  late MiningAction onyx;
  late MiningAction meteorite;

  setUpAll(() async {
    await loadTestRegistries();
    throne = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
    onyx = throne.mining.byId(const MelvorId('melvorTotH:Onyx'))!;
    meteorite = throne.mining.meteorite!;
  });

  MiningAction rock(String id) => throne.mining.byId(MelvorId(id))!;

  int veinHp(GlobalState state, MiningAction rock) =>
      state.miningState.rockState(rock.id.localId).veinHp;

  GlobalState miner({int onyxHp = 0}) =>
      GlobalState.test(
        throne,
        skillStates: {
          Skill.mining: SkillState(xp: startXpForLevel(100), masteryPoolXp: 0),
        },
      ).copyWith(
        miningState: MiningPersistentState(
          rockStates: {onyx.id.localId: MiningState(veinHp: onyxHp)},
        ),
      );

  test('gem rocks and Meteorite are veins; level 100+ ore finds gem veins', () {
    expect(onyx.isVein, isTrue);
    expect(onyx.gemVeinWeight, 17);
    expect(meteorite.isVein, isTrue);
    expect(meteorite.gemVeinWeight, 0);
    expect(
      throne.mining.gemVeins.map((r) => r.id.localId.name),
      unorderedEquals(['Onyx', 'Oricha', 'Cerulean']),
    );
    expect(rock('melvorTotH:Corundumite_Ore').givesGemVeins, isTrue);
    expect(rock('melvorTotH:Corundumite_Ore').isVein, isFalse);
    expect(rock('melvorD:Copper_Ore').givesGemVeins, isFalse);
    expect(rock('melvorTotH:Pure_Essence').givesGemVeins, isFalse);
  });

  test('an empty vein cannot be mined', () {
    expect(miner().cannotStartReason(onyx), 'No Onyx vein found');
    expect(miner(onyxHp: 3).canStartAction(onyx), isTrue);
    expect(miner(onyxHp: 3).miningRockCurrentHp(onyx), 3);
  });

  test('mining a vein spends its HP and stops when it is empty', () {
    final state = miner(onyxHp: 2).startAction(onyx, random: Random(0));
    final builder = StateUpdateBuilder(state);
    // Three 3s swings: the third can't start.
    consumeTicks(builder, 100, random: Random(0));
    final after = builder.build();
    expect(veinHp(after, onyx), 0);
    expect(after.activeActivity, isNull);
    expect(after.inventory.countById(onyx.productId), greaterThanOrEqualTo(2));
    // A vein never respawns.
    expect(after.miningState.rockState(onyx.id.localId).isDepleted, isFalse);
  });

  test('vein size odds add up to their total weight', () {
    expect(
      veinSizeOdds(gemVeinSizes).fold(0, (sum, size) => sum + size.$1),
      veinSizeWeight,
    );
  });

  group('gem veins', () {
    test('chance is 200/375% raised by gemVeinChance', () {
      expect(gemVeinChance(StubModifierProvider()), closeTo(0.5333, 1e-4));
      expect(
        gemVeinChance(StubModifierProvider({'gemVeinChance': 100})),
        closeTo(1.0667, 1e-4),
      );
    });

    test('a found vein adds 6 to 60 HP to one gem vein', () {
      final corundumite = rock('melvorTotH:Corundumite_Ore');
      // A huge gemVeinChance makes every roll find a vein.
      final modifiers = StubModifierProvider({'gemVeinChance': 1000000});
      final random = Random(1);
      for (var i = 0; i < 50; i++) {
        final builder = StateUpdateBuilder(GlobalState.test(throne));
        rollForGemVein(builder, corundumite, modifiers, random);
        final found = [
          for (final vein in throne.mining.gemVeins)
            veinHp(builder.state, vein),
        ].where((hp) => hp > 0).toList();
        expect(found, hasLength(1));
        expect(found.single, inInclusiveRange(6, 60));
      }
    });

    // Mining.rollForRandomGemVein counts each find and its HP in Mining's
    // statistics and notifies the player.
    test('a found vein is counted and reported', () {
      final corundumite = rock('melvorTotH:Corundumite_Ore');
      final builder = StateUpdateBuilder(GlobalState.test(throne));
      rollForGemVein(
        builder,
        corundumite,
        StubModifierProvider({'gemVeinChance': 1000000}),
        Random(1),
      );
      final (vein, hp) = [
        for (final vein in throne.mining.gemVeins)
          if (veinHp(builder.state, vein) > 0)
            (vein, veinHp(builder.state, vein)),
      ].single;
      final state = builder.build();
      expect(state.statistics.skillStat(Skill.mining, SkillStat.veinsFound), 1);
      expect(
        state.statistics.skillStat(Skill.mining, SkillStat.veinHpFound),
        hp,
      );
      expect(builder.changes.veinHpFound.counts, {vein.id.localId: hp});
    });

    test('lower-level rocks never find gem veins', () {
      final builder = StateUpdateBuilder(GlobalState.test(throne));
      rollForGemVein(
        builder,
        rock('melvorD:Copper_Ore'),
        StubModifierProvider({'gemVeinChance': 1000000}),
        Random(0),
      );
      for (final vein in throne.mining.gemVeins) {
        expect(veinHp(builder.state, vein), 0);
      }
    });
  });

  group('meteorites', () {
    test('studying a constellation can locate a meteorite', () {
      final constellation = throne.astrology.actions.first;
      expect(constellation.canLocateMeteorites, isTrue);
      expect(meteoriteChance(constellation, StubModifierProvider()), 0.25);

      final builder = StateUpdateBuilder(GlobalState.test(throne));
      rollForMeteorite(
        builder,
        constellation,
        StubModifierProvider({'meteoriteLocationChance': 100}),
        Random(0),
      );
      expect(veinHp(builder.state, meteorite), inInclusiveRange(5, 24));
      // Mining.addMeteoriteVein counts it under Astrology.
      final stats = builder.build().statistics;
      expect(stats.skillStat(Skill.astrology, SkillStat.veinsFound), 1);
    });

    test('a constellation that cannot locate meteorites never does', () {
      const constellation = AstrologyAction(
        id: ActionId(MelvorId('melvorD:Astrology'), MelvorId('test:Void')),
        name: 'Void',
        unlockLevel: 1,
        xp: 1,
        media: '',
        skillIds: [],
        standardModifiers: [],
        uniqueModifiers: [],
        canLocateMeteorites: false,
      );
      expect(
        meteoriteChance(
          constellation,
          StubModifierProvider({'meteoriteLocationChance': 100}),
        ),
        0,
      );
    });

    test('without Throne of the Herald there is no Meteorite rock', () {
      expect(testRegistries.mining.meteorite, isNull);
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollForMeteorite(
        builder,
        testRegistries.astrology.actions.first,
        StubModifierProvider({'meteoriteLocationChance': 100}),
        Random(0),
      );
      expect(builder.state.miningState.rockStates, isEmpty);
    });
  });
}
