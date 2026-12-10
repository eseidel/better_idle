import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _bane = MelvorId('melvorF:Bane');
const _aeris = MelvorId('melvorF:Aeris');
const _herald = MelvorId('melvorTotH:TheHerald');
const _grasslands = MelvorId('melvorF:Grasslands');
const _statues = MelvorId('melvorF:Statues');

// Melvor: township.js `Township.addProvidedStats` adds the worshipped
// deity's modifiers and each reached checkpoint's to the global table.
void main() {
  late TownshipRegistry registry;

  setUpAll(() async {
    await loadTestRegistries();
    registry = testRegistries.township;
  });

  GlobalState town(MelvorId deity) => GlobalState.test(
    testRegistries,
    township: TownshipState(registry: registry, worshipId: deity),
  );

  test('building production and cost stay out of the global modifiers', () {
    final aeris = registry.deityById(_aeris)!;
    expect(aeris.baseModifiers.buildingProduction, isNotEmpty);
    expect(aeris.globalModifiers(aeris.checkpoints.length), isEmpty);
    expect(aeris.hasCheckpointOthers, isFalse);
  });

  test("Bane's base modifiers enable Nightfall", () {
    expect(town(_aeris).townshipModifiers.rareSeasonOrders, isEmpty);
    expect(town(_bane).townshipModifiers.rareSeasonOrders, [4]);
  });

  test("the deity's description lists its global modifiers", () {
    final bane = registry.deityById(_bane)!;
    final lines = bane.describeModifiers(
      (id) => id.localId,
      describeOthers: (modifiers) => testRegistries.modifierMetadata
          .describeModifiers(modifiers, numberMultiplier: 10),
    );
    expect(lines, contains(contains('Nightfall')));
    // Without a describer, only the town effects are listed.
    expect(
      bane.describeModifiers((id) => id.localId),
      isNot(contains(contains('Nightfall'))),
    );
  });

  test('no deity, no deity modifiers', () {
    final none = GlobalState.test(
      testRegistries,
      township: TownshipState(registry: registry),
    );
    expect(none.townshipModifiers.rareSeasonOrders, isEmpty);
  });

  test("The Herald's 95% checkpoint lowers repair cost", () async {
    final heraldData = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
    final herald = heraldData.township.deityById(_herald)!;
    expect(herald.hasCheckpointOthers, isTrue);
    expect(herald.checkpointsReachedAt(94), 4);
    expect(herald.checkpointsReachedAt(95), 5);
    expect(herald.checkpointsReachedAt(0), 0);

    GlobalState heraldTown({int statues = 0}) => GlobalState.test(
      heraldData,
      township: TownshipState(registry: heraldData.township, worshipId: _herald)
          .withBiomeState(
            _grasslands,
            BiomeState(buildings: {_statues: BuildingState(count: statues)}),
          ),
    );
    final low = heraldTown();
    expect(low.township.worshipPercent, 0);
    expect(low.townshipModifiers.rareSeasonOrders, [5]);

    final devout = heraldTown(statues: 1000);
    expect(devout.township.worshipPercent, 100);
    expect(
      devout.townshipModifiers.repairCostPercent -
          low.townshipModifiers.repairCostPercent,
      -25,
    );
  });
}
