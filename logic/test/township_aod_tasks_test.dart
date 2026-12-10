import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Atlas of Discovery's Township tasks with Cartography goals
/// (townshipTasks.js `TownshipPoiDiscoveryGoal`, `TownshipMapRefinementGoal`).
void main() {
  late Registries aod;
  const melvorMap = MelvorId('melvorAoD:Melvor');

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  TownshipTask task(String localId) =>
      aod.township.taskById(MelvorId('melvorAoD:$localId'));

  GlobalState town({int discovered = 0, int refinements = 0}) {
    final points = aod.cartography.worldMapById(melvorMap)!.pointsOfInterest;
    return GlobalState.test(
      aod,
      cartography: CartographyState(
        maps: {
          melvorMap: WorldMapState(
            discoveredPoints: {
              for (final poi in points.take(discovered)) poi.id,
            },
          ),
        },
      ),
      statistics: Statistics(
        general: {GeneralStat.mapRefinementsPurchased: refinements},
      ),
    );
  }

  test('loads numPOIs and numRefinements goals', () {
    final poi = task('AoD11').goals.single;
    expect(poi.type, TaskGoalType.pointsDiscovered);
    expect(poi.id, melvorMap);
    expect(poi.quantity, 20);
    expect(
      poi.displayName(aod.items, aod.combat, cartography: aod.cartography),
      'points of interest in Melvor',
    );

    final refinement = task('AoD19').goals.single;
    expect(refinement.type, TaskGoalType.mapRefinements);
    expect(refinement.quantity, 20);
    expect(
      refinement.asset(aod.items, aod.combat),
      Skill.cartography.assetPath,
    );
  });

  test('a points-of-interest goal counts discoveries on its map', () {
    final id = task('AoD11').id;
    final goal = task('AoD11').goals.single;
    expect(town(discovered: 19).taskGoalProgress(id, goal), 19);
    expect(town(discovered: 19).isTaskComplete(id), isFalse);
    expect(town(discovered: 20).isTaskComplete(id), isTrue);
  });

  test('a map refinement goal counts refinements bought', () {
    final id = task('AoD19').id;
    expect(town(refinements: 19).isTaskComplete(id), isFalse);
    expect(town(refinements: 20).isTaskComplete(id), isTrue);
  });
}
