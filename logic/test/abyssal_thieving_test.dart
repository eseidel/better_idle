import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal Thieving NPCs (thieving2.js): realm-scoped,
/// gated on an abyssal level and the player's damage type, paying Abyssal
/// Pieces and abyssal XP.
/// Returns [_value] for every roll.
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

void main() {
  late Registries abyss;
  late ThievingAction turnedMan;
  late ThievingAction man;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    turnedMan = abyss.thieving.byId(const MelvorId('melvorItA:TurnedMan'))!;
    man = abyss.thieving.byId(const MelvorId('melvorF:MAN'))!;
  });

  /// A level 99 thief with the Abyssal realm open, holding [weapon].
  GlobalState abyssalThief({String? weapon}) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.thieving: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
    },
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    equipment: Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {
        if (weapon != null)
          EquipmentSlot.weapon: abyss.items.byId(MelvorId(weapon)),
      },
    ),
  );

  test('abyssal NPCs load with Into the Abyss only', () {
    expect(
      testRegistries.thieving.actions.where(
        (a) => a.placement.realm != Realm.melvor,
      ),
      isEmpty,
    );
    // The Turned Man's data: abyssalLevel 1, baseAbyssalExperience 1052,
    // currencyDrops [AbyssalPieces 15], allowedDamageTypeIDs [Abyssal].
    expect(turnedMan.placement.realm, Realm.abyssal);
    expect(turnedMan.placement.abyssalLevel, 1);
    expect(turnedMan.placement.abyssalXp, 1052);
    expect(turnedMan.unlockLevel, 99);
    expect(turnedMan.currencyDrops, [
      const CurrencyStack(Currency.abyssalPieces, 15),
    ]);
    expect(turnedMan.allowedDamageTypes, {DamageType.abyssal});
    expect(turnedMan.area.name, 'Crimson Village');
    expect(turnedMan.area.realm, Realm.abyssal);
    expect(abyssalThief().realmsForSkill(Skill.thieving), [
      Realm.melvor,
      Realm.abyssal,
    ]);
  });

  // isCorrectRealmForGeneralRareDrop: the abyssal general rares (Abyssal
  // Hourglass, Silent Top) name the Abyssal realm only.
  test('abyssal general rares drop from abyssal NPCs only', () {
    Set<String> rares(ThievingAction npc) => {
      for (final drop in npc.generalRareDrops) drop.itemId.localId,
    };
    expect(rares(turnedMan), contains('Abyssal_Hourglass_Upright'));
    expect(rares(man), isNot(contains('Abyssal_Hourglass_Upright')));
    expect(rares(man), contains('Bobbys_Pocket'));
    expect(rares(turnedMan), isNot(contains('Bobbys_Pocket')));
  });

  // Thieving.startThieving: canUseWithDamageType, else no start.
  test('needs an allowed damage type to start', () {
    expect(turnedMan.allowsDamageType(DamageType.normal), isFalse);
    // The base game's NPCs allow only Normal damage, so an abyssal weapon
    // can't pickpocket them.
    expect(man.allowedDamageTypes, {DamageType.normal});
    expect(man.allowsDamageType(DamageType.abyssal), isFalse);

    final unarmed = abyssalThief();
    expect(unarmed.cannotStartReason(turnedMan), 'Needs Abyssal Damage');
    expect(
      () => unarmed.startAction(turnedMan, random: Random(1)),
      throwsA(isA<ActionLockedException>()),
    );
    final armed = abyssalThief(weapon: 'melvorItA:Abyssium_Sword');
    expect(armed.playerDamageType, DamageType.abyssal);
    expect(armed.cannotStartReason(turnedMan), isNull);
  });

  test('a success pays Abyssal Pieces and abyssal XP, not GP', () {
    final state = abyssalThief(
      weapon: 'melvorItA:Abyssium_Sword',
    ).startAction(turnedMan, random: Random(1));
    final builder = StateUpdateBuilder(state);
    // A roll of 0 succeeds and gives the least of each currency.
    expect(
      completeThievingAction(builder, turnedMan, _FixedRandom(0)),
      ThievingOutcome.succeeded,
    );
    final after = builder.build();
    expect(after.currency(Currency.abyssalPieces), 1);
    expect(after.gp, 0);
    final skillState = after.skillState(Skill.thieving);
    expect(skillState.abyssalXp, 1052);
    expect(skillState.xp, startXpForLevel(99), reason: 'no normal XP');
  });

  // Thieving.preAction stops when the damage type no longer fits.
  test('dropping the weapon mid-action stops pickpocketing', () {
    final armed = abyssalThief(
      weapon: 'melvorItA:Abyssium_Sword',
    ).startAction(turnedMan, random: Random(1));
    final unarmed = armed.copyWith(
      equipment: armed.equipment.copyWith(gearSlots: const {}),
    );
    final builder = StateUpdateBuilder(unarmed);
    consumeTicks(
      builder,
      2 * ticksFromDuration(thievingDuration),
      random: Random(1),
    );
    final after = builder.build();
    expect(after.currentActionId, isNull);
    expect(after.currency(Currency.abyssalPieces), 0);
  });
}
