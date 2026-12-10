// cspell:words Abyssium
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

void main() {
  late Registries abyss;
  late Item abyssalSword;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    abyssalSword = abyss.items.byId(const MelvorId('melvorItA:Abyssium_Sword'));
  });

  Iterable<T> abyssal<T extends CombatZone>(Iterable<T> zones) =>
      zones.where((zone) => zone.rules.realm == Realm.abyssal);

  SlayerArea slayerArea(String id) =>
      abyss.slayer.areas.byId(MelvorId('melvorItA:$id'))!;

  /// A fresh state with an Abyssal weapon in hand.
  GlobalState armed() => GlobalState.test(
    abyss,
    equipment: const Equipment.empty()
        .equipGear(abyssalSword, EquipmentSlot.weapon)
        .$1,
  );

  /// [state] once Into the Abyss is cleared, which opens the Abyssal realm.
  GlobalState realmOpen(GlobalState state) => state.copyWith(
    dungeonCompletions: {
      ...state.dungeonCompletions,
      const MelvorId('melvorItA:Into_The_Abyss'): 1,
    },
  );

  group('data', () {
    test('loads the abyssal areas, slayer areas, strongholds and depths', () {
      expect(abyssal(abyss.combat.areas.all), hasLength(12));
      expect(abyssal(abyss.slayer.areas.all), hasLength(14));
      expect(abyssal(abyss.combat.strongholds.all), hasLength(4));
      final depths = abyssal(abyss.combat.dungeons.all).toList();
      expect(depths, hasLength(8));
      expect(depths.first.name, 'Depths of Woe');
      expect(depths.first.rules.allowedDamageTypes, {DamageType.abyssal});
      // The ninth depth is in the Eternal realm.
      final ninth = abyss.combat.dungeons.byId(
        const MelvorId('melvorItA:Depth9'),
      );
      expect(ninth.rules.realm, Realm.eternal);
      expect(ninth.rules.allowedDamageTypes, {DamageType.eternal});
    });

    test('every abyssal area fights in the Reversed triangle', () {
      for (final zone in <CombatZone>[
        ...abyssal(abyss.combat.areas.all),
        ...abyssal(abyss.slayer.areas.all),
        ...abyssal(abyss.combat.strongholds.all),
      ]) {
        expect(
          zone.rules.combatTriangleSetId,
          const MelvorId('melvorItA:Reversed'),
          reason: zone.name,
        );
      }
    });

    test('AbyssDepthCompletion counts the depth like a dungeon '
        '(AbyssDepthRequirement)', () {
      final smoggy = abyss.combat.areas.byId(
        const MelvorId('melvorItA:SmoggyPlain'),
      )!;
      expect(smoggy.entryRequirements, [
        const DungeonCompletionRequirement(
          dungeonId: MelvorId('melvorItA:Depth1'),
          count: 1,
        ),
      ]);
    });

    test('the base game loads no abyssal areas', () async {
      final base = await loadCachedRegistries();
      expect(abyssal(base.combat.areas.all), isEmpty);
      expect(abyssal(base.slayer.areas.all), isEmpty);
    });
  });

  group('entry', () {
    test('an abyssal slayer area needs its abyssal Slayer level', () {
      final grove = slayerArea('TangledGrove');
      expect(
        grove.entryRequirements,
        contains(const AbyssalLevelRequirement(skill: Skill.slayer, level: 5)),
      );
      final ready = realmOpen(armed()).meetingEntryRequirementsOf(grove);
      expect(ready.skillState(Skill.slayer).abyssalLevel, 5);
      expect(ready.meetsEntryRequirements(grove), isTrue);
    });

    test('the Abyssal realm must be open (Realm.isUnlocked)', () {
      final grove = slayerArea('TangledGrove');
      final closed = armed().meetingEntryRequirementsOf(grove);
      expect(closed.isRealmUnlocked(Realm.abyssal), isFalse);
      expect(closed.meetsEntryRequirements(grove), isFalse);
      expect(closed.zonesInOpenRealms([grove]), isEmpty);
      expect(
        () => closed.startSlayerAreaCombat(
          area: grove,
          monster: abyss.combat.monsterById(grove.monsterIds.first),
          random: Random(0),
        ),
        throwsStateError,
      );

      final open = realmOpen(closed);
      expect(open.zonesInOpenRealms([grove]), [grove]);
    });

    test('a depth opens later areas once completed', () {
      final smoggy = abyss.combat.areas.byId(
        const MelvorId('melvorItA:SmoggyPlain'),
      )!;
      final state = realmOpen(armed());
      expect(state.meetsEntryRequirements(smoggy), isFalse);
      expect(
        state.meetingEntryRequirementsOf(smoggy).meetsEntryRequirements(smoggy),
        isTrue,
      );
    });
  });

  test('a depth is fought like a dungeon, with its passives', () {
    final depth = abyss.combat.dungeons.byId(
      const MelvorId('melvorItA:Depth1'),
    );
    final state = realmOpen(
      armed(),
    ).meetingEntryRequirementsOf(depth).startDungeon(depth, random: Random(0));
    expect(state.fightZone, depth);
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, 100, random: Random(1));
    // A fresh character is no match for the Abyss, but the fight runs.
    expect(
      builder.build().statistics.generalStat(GeneralStat.damageTaken),
      greaterThan(0),
    );
  });
}
