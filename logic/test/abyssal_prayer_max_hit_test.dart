// maxHitWith2AbyssalPrayers: percent max hit while two or more abyssal
// prayers are active (Player.getMaxHitModifier).
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  const levels = MonsterLevels(
    hitpoints: 10,
    attack: 50,
    strength: 50,
    defense: 50,
    ranged: 50,
    magic: 50,
  );

  int maxHit(int abyssalPrayers, {num modifier = 20}) =>
      PlayerCombatStats.compute(
        levels: levels,
        attackStyle: AttackStyle.stab,
        bonuses: StubModifierProvider({'maxHitWith2AbyssalPrayers': modifier}),
        abyssalPrayers: abyssalPrayers,
        numberMultiplier: 10,
      ).maxHit;

  test('needs two abyssal prayers', () {
    final base = maxHit(0, modifier: 0);
    expect(maxHit(1), base);
    expect(maxHit(2), (base * 1.2).floor());
    expect(maxHit(3), (base * 1.2).floor());
  });

  test('counts the active abyssal prayers', () {
    final abyssal = abyss.prayers.all
        .where((prayer) => prayer.book == PrayerBook.abyssal)
        .take(2)
        .map((prayer) => prayer.id)
        .toSet();
    expect(abyssal, hasLength(2));

    int playerMaxHit(Equipment equipment, Set<MelvorId> active) =>
        PlayerCombatStats.fromState(
          GlobalState.test(
            abyss,
            equipment: equipment,
            prayer: PrayerState(active: active),
          ),
          conditionContext: ConditionContext.empty,
        ).maxHit;

    final ring = ringWithModifier('maxHitWith2AbyssalPrayers', 20);
    const none = Equipment.empty();
    expect(
      playerMaxHit(ring, {abyssal.first}),
      playerMaxHit(none, {abyssal.first}),
    );
    expect(
      playerMaxHit(ring, abyssal),
      greaterThan(playerMaxHit(none, abyssal)),
    );
  });
}
