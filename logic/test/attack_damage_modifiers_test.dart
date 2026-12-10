// Attack damage modifiers that depend on the fight: flat damage from hit
// points, damage per active effect, damage taken by hit points lost, misses
// turned into hits, and currency per monster combat level on a kill.
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  // Character.getNormalFlatAttackDamageBonus.
  group('flatAttackDamageBonus', () {
    num bonus(Map<String, num> modifiers, {int targetHp = 5000}) =>
        CombatCalculator.flatAttackDamageBonus(
          (name) => modifiers[name] ?? 0,
          targetHp: targetHp,
          targetMaxHp: 8000,
          selfMaxHp: 990,
          numberMultiplier: 10,
        );

    test('none without the modifiers', () => expect(bonus(const {}), 0));

    test('percent of the target current and max hit points', () {
      expect(bonus(const {'damageBasedOnCurrentHitpoints': 1}), 50);
      expect(bonus(const {'damageBasedOnMaxHitpoints': 0.5}), 40);
    });

    test('target-based damage caps at 1000 displayed hit points', () {
      expect(
        bonus(const {'damageBasedOnCurrentHitpoints': 50}, targetHp: 50000),
        10000,
      );
    });

    test('damageBasedOnMaxHitpointsSelf reads the attacker', () {
      expect(bonus(const {'damageBasedOnMaxHitpointsSelf': 10}), 99);
    });

    // Character.getNormalFlatAttackDamageBonus: the lifesteal modifier adds
    // damage too, uncapped (getFlatLifestealBonus heals the same amount).
    test('lifestealDamageBasedOnCurrentHitpoints adds uncapped damage', () {
      expect(bonus(const {'lifestealDamageBasedOnCurrentHitpoints': 2}), 100);
      expect(
        bonus(const {
          'lifestealDamageBasedOnCurrentHitpoints': 50,
        }, targetHp: 50000),
        25000,
      );
    });
  });

  // Character.getDamageModifiers: getDamageDealtModifier and the target's
  // getDamageTakenModifier.
  group('situationalDamageModifier', () {
    test('damageDealtPerEffect counts the attacker effects', () {
      expect(
        CombatCalculator.situationalDamageModifier(
          damageDealtPerEffect: 2,
          attackerEffects: 3,
          damageTakenBasedOnHP: 0,
          targetHpPercent: 50,
        ),
        6,
      );
    });

    test('damageTakenBasedOnHP per percent of hit points lost', () {
      expect(
        CombatCalculator.situationalDamageModifier(
          damageDealtPerEffect: 0,
          attackerEffects: 3,
          damageTakenBasedOnHP: 0.05,
          targetHpPercent: 40,
        ),
        closeTo(3, 1e-9),
      );
    });
  });

  group('in a fight', () {
    CombatAction plant() => testRegistries.combatAction('Plant');

    GlobalState fight(Equipment equipment, {int ticks = 3000}) {
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
      ).startAction(plant(), random: Random(3));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, ticks, random: Random(3));
      return builder.build();
    }

    // Character.rollToHit: a miss becomes a hit at convertMissIntoHit.
    test('convertMissIntoHit at 100% never misses', () {
      int misses(Equipment equipment) => fight(
        equipment,
      ).statistics.monsterStat(plant().id.localId, MonsterStat.playerMisses);
      expect(misses(const Equipment.empty()), greaterThan(0));
      expect(misses(ringWithModifier('convertMissIntoHit', 100)), 0);
    });

    // Character.attack adds the flat bonus to every hit.
    test('flat damage from the attacker max hit points lands', () {
      double perHit(Equipment equipment) {
        final stats = fight(equipment).statistics;
        final id = plant().id.localId;
        return stats.monsterStat(id, MonsterStat.damageDealt) /
            stats.monsterStat(id, MonsterStat.playerHits);
      }

      expect(
        perHit(ringWithModifier('damageBasedOnMaxHitpointsSelf', 100)),
        greaterThan(perHit(const Equipment.empty())),
      );
    });

    // Player.rewardCurrencyForKill: combat level times the value, per kill.
    test('flatCurrencyGainOnMonsterKillBasedOnCombatLevel', () {
      final plain = fight(const Equipment.empty());
      final paid = fight(
        ringWithModifier(
          'flatCurrencyGainOnMonsterKillBasedOnCombatLevel',
          10,
          scope: ModifierScope(currencyId: Currency.gp.id),
        ),
      );
      final kills = plain.statistics.monsterKills[plant().id.localId]!;
      expect(kills, greaterThan(0));
      expect(paid.statistics.monsterKills[plant().id.localId], kills);
      expect(
        paid.currency(Currency.gp) - plain.currency(Currency.gp),
        kills * plant().combatLevel * 10,
      );
    });
  });
}
