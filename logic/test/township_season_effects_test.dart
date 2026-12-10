import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A season's conditional modifiers, enemy modifiers and combat effects
/// reach combat like its modifiers do (township.js `computeProvidedStats`
/// adds `townData.season.stats`): Solar Eclipse's faster respawns with
/// Normal damage, Eternal Darkness's corruptions and on-hit effects.
void main() {
  const solarEclipse = MelvorId('melvorF:SolarEclipse');
  const eternalDarkness = MelvorId('melvorItA:EternalDarkness');
  const aeris = MelvorId('melvorF:Aeris');

  setUpAll(loadTestRegistries);

  GlobalState town(Registries registries, MelvorId? seasonId) =>
      GlobalState.test(
        registries,
        township: TownshipState(
          registry: registries.township,
          worshipId: aeris,
          seasonId: seasonId,
        ),
      );

  ModifierProvider combat(GlobalState state, DamageType damageType) =>
      state.createCombatModifierProvider(
        conditionContext: ConditionContext(playerDamageType: damageType),
      );

  test('Solar Eclipse speeds respawns only with Normal damage', () {
    final eclipse = town(testRegistries, solarEclipse);
    expect(
      combat(eclipse, DamageType.normal).flatMonsterRespawnInterval,
      -1000,
    );
    expect(combat(eclipse, DamageType.pure).flatMonsterRespawnInterval, 0);
    expect(
      combat(
        town(testRegistries, null),
        DamageType.normal,
      ).flatMonsterRespawnInterval,
      0,
    );
  });

  test('Eternal Darkness corrupts enemies and adds on-hit effects', () async {
    final abyss = await loadCachedRegistries(
      expansions: {Expansion.intoTheAbyss},
    );
    final season = abyss.township.seasons.firstWhere(
      (s) => s.id == eternalDarkness,
    );
    expect(season.enemyModifiers.byName('extraCorruptions')?.totalValue, 3);
    expect(season.combatEffects, hasLength(5));

    final dark = town(abyss, eternalDarkness).modifierTable;
    final plain = town(abyss, null).modifierTable;
    expect(
      dark.enemyModifiers.where((m) => m.name == 'extraCorruptions'),
      isNotEmpty,
    );
    expect(
      plain.enemyModifiers.where((m) => m.name == 'extraCorruptions'),
      isEmpty,
    );
    expect(dark.applicators.length, greaterThan(plain.applicators.length));
  });
}
