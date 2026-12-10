import 'package:logic/src/data/agility.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';

/// The modifiers an agility obstacle gives its own completion: Agility's
/// bonuses for obstacles with a harmful modifier (negative obstacles) and
/// for the size of the course (Melvor: `Agility.getXPModifier`,
/// `getMasteryXPModifier` and `getCurrencyModifier`).
extension AgilityObstacleModifiers on GlobalState {
  /// Whether [obstacle] has a modifier that hurts the player
  /// (`AgilityObstacle.hasNegativeModifiers`).
  bool hasNegativeModifiers(AgilityObstacle obstacle) {
    final metadata = registries.modifierMetadata;
    return obstacle.modifiers.modifiers.any(
      (modifier) => modifier.entries.any(
        (entry) =>
            metadata.byId(modifier.name)?.isHarmful(entry.value) ??
            entry.value < 0,
      ),
    );
  }

  /// What completing [obstacle] gives on top of the player's modifiers, read
  /// from [modifiers] (which do not yet include these). Empty for most
  /// players, which keeps the plain provider.
  ModifierDataSet agilityObstacleModifiers(
    AgilityObstacle obstacle,
    ModifierAccessors modifiers,
  ) {
    final negative = hasNegativeModifiers(obstacle);
    // Each course counts its own (Agility.getCurrencyModifier).
    final activeObstacles = agility
        .course(obstacle.placement.realm)
        .activeObstacleCount;
    final result = <ModifierData>[];

    void add(String name, num value, {Currency? currency}) {
      if (value == 0) return;
      result.add(
        ModifierData(
          name: name,
          entries: [
            ModifierEntry(
              value: value,
              scope: currency == null
                  ? null
                  : ModifierScope(currencyId: currency.id),
            ),
          ],
        ),
      );
    }

    if (negative) {
      add('skillXP', modifiers.xpFromNegativeObstacles);
      add('masteryXP', modifiers.masteryXPFromNegativeObstacles);
    }
    for (final reward in obstacle.currencyRewards) {
      final currency = reward.currency;
      final fromNegative = negative
          ? modifiers.currencyGainFromNegativeObstacles(currency: currency)
          : 0;
      final perObstacle =
          activeObstacles *
          modifiers.currencyGainFromAgilityPerActiveObstacle(
            currency: currency,
          );
      add('currencyGain', fromNegative + perObstacle, currency: currency);
    }
    return ModifierDataSet(result);
  }
}
