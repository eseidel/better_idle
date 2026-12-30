import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/item_change_row.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Shared state for [WelcomeBackDialog], allowing in-place transitions
/// between loading (progress bar) and results states.
class WelcomeBackState {
  final progress = ValueNotifier<double>(0);
  final result = ValueNotifier<TimeAway?>(null);
  final awayDuration = ValueNotifier<Duration>(Duration.zero);

  /// What the game is doing now ([GlobalState.activityLabel]), or null
  /// when idle.
  final currently = ValueNotifier<String?>(null);

  /// Resets all notifiers to their initial state.
  void reset() {
    result.value = null;
    progress.value = 0;
    currently.value = null;
  }

  void dispose() {
    progress.dispose();
    result.dispose();
    awayDuration.dispose();
    currently.dispose();
  }
}

/// A dialog shown when returning to the app after being away.
///
/// Driven by [WelcomeBackState] notifiers so the dialog can transition
/// in-place between loading (progress bar) and results states. When
/// [WelcomeBackState.result] is non-null, results are shown; otherwise a
/// progress bar is displayed.
class WelcomeBackDialog extends StatelessWidget {
  const WelcomeBackDialog({required this.state, super.key});

  /// Why the action stopped while the player was away, and after how long,
  /// or null if it is still running (#841).
  static String? stoppedMessage(TimeAway timeAway) {
    final name = timeAway.activeAction?.name;
    final why = switch (timeAway.stopReason) {
      ActionStopReason.stillRunning => null,
      ActionStopReason.outOfInputs =>
        name == null
            ? 'ran out of materials'
            : 'ran out of materials for $name',
      ActionStopReason.inventoryFull => 'the bank was full',
      ActionStopReason.playerDied => 'you died',
      ActionStopReason.slayerTaskComplete => 'your slayer task was done',
      ActionStopReason.outOfRunes => 'ran out of runes for your spell',
      ActionStopReason.outOfAmmo => 'ran out of ammo for your weapon',
      ActionStopReason.stunned => 'you were stunned',
      ActionStopReason.sequenceComplete => 'the dungeon was cleared',
      ActionStopReason.combatEventAreaComplete => 'the area was cleared',
      ActionStopReason.wrongDamageType =>
        "your damage type can't pickpocket ${name ?? 'them'}",
    };
    if (why == null) return null;
    final after = timeAway.stoppedAfter;
    return after == null
        ? 'Stopped: $why.'
        : 'Stopped after ${approximateDuration(after)}: $why.';
  }

  final WelcomeBackState state;

  /// Calculates per-hour rate from total count and duration.
  double? _perHour(int count, Duration duration) {
    if (duration.inSeconds == 0) return null;
    return count * 3600.0 / duration.inSeconds;
  }

  /// Formats a per-hour rate string.
  String _perHourString(double rate) {
    return '${formatCount(rate.round())}/hr';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TimeAway?>(
      valueListenable: state.result,
      builder: (context, resolvedTimeAway, _) {
        if (resolvedTimeAway != null) {
          return _buildResults(context, resolvedTimeAway);
        }
        // Still loading - show progress bar
        return ValueListenableBuilder<double>(
          valueListenable: state.progress,
          builder: (context, progressValue, _) {
            return ValueListenableBuilder<Duration>(
              valueListenable: state.awayDuration,
              builder: (context, durationValue, _) {
                return AlertDialog(
                  title: const Column(children: [Text('Welcome Back!')]),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'You were away for '
                        '${approximateDuration(durationValue)}.',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 16),
                      const Text('Processing...'),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: progressValue),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildResults(BuildContext context, TimeAway timeAway) {
    final activeSkill = timeAway.activeSkill;
    final duration = timeAway.duration;
    final changes = timeAway.changes;
    final registries = timeAway.registries;

    return AlertDialog(
      title: Column(
        children: [
          if (activeSkill != null) ...[
            SkillImage(skill: activeSkill, size: 64),
            const SizedBox(height: 8),
          ],
          const Text('Welcome Back!', style: TextStyle(fontSize: 30)),
        ],
      ),
      content: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'You were away for ${approximateDuration(duration)}.',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              ValueListenableBuilder<String?>(
                valueListenable: state.currently,
                builder: (context, currently, _) =>
                    Text('Currently: ${currently ?? 'Idle'}'),
              ),
              if (stoppedMessage(timeAway) case final stopped?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    stopped,
                    style: const TextStyle(color: Style.warningColor),
                  ),
                ),
              const SizedBox(height: 16),

              // 1. XP gained (including per hour estimates)
              if (changes.skillXpChanges.isNotEmpty) ...[
                ...changes.skillXpChanges.entries.map((entry) {
                  final xpGained = entry.value;
                  final skill = entry.key;
                  final xpPerHour = timeAway.predictedXpPerHour[skill];
                  final xpText = signedCountString(xpGained);
                  final prediction = xpPerHour != null
                      ? ' (${formatCount(xpPerHour)}/hr)'
                      : '';

                  final xpColor = xpGained > 0
                      ? Style.successColor
                      : Style.errorColor;

                  return Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(xpText, style: TextStyle(color: xpColor)),
                        const SizedBox(width: 4),
                        SkillImage(skill: skill, size: 16),
                        const SizedBox(width: 4),
                        Flexible(child: Text('xp$prediction')),
                      ],
                    ),
                  );
                }),
              ],

              // Level changes (shown after XP for emphasis)
              if (changes.skillLevelChanges.isNotEmpty) ...[
                ...changes.skillLevelChanges.entries.map((entry) {
                  final skill = entry.key;
                  final levelChange = entry.value;
                  final levelsGained = levelChange.levelsGained;
                  final range =
                      '${levelChange.startLevel}->${levelChange.endLevel}';
                  return Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SkillImage(skill: skill, size: 16),
                        const SizedBox(width: 4),
                        if (levelsGained > 1) ...[
                          const Text('gained '),
                          Text(
                            '$levelsGained',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Style.successColor,
                            ),
                          ),
                          Text(' levels $range!'),
                        ] else ...[
                          const Text('level up '),
                          Text(
                            range,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Style.successColor,
                            ),
                          ),
                          const Text('!'),
                        ],
                      ],
                    ),
                  );
                }),
              ],

              // 2. # of NPCs killed (with per hour estimates), by type
              if (changes.monstersKilled.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.monstersKilled.entries.map((entry) {
                  final monsterId = entry.key;
                  final count = entry.value;
                  final monster = registries.combat.monsterById(monsterId);
                  final rate = _perHour(count, duration);
                  final rateText = rate != null
                      ? ' (${_perHourString(rate)})'
                      : '';
                  return Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Killed '),
                        Text(
                          '$count',
                          style: const TextStyle(color: Style.successColor),
                        ),
                        const SizedBox(width: 4),
                        if (monster.media != null)
                          CachedImage(assetPath: monster.media, size: 16),
                        const SizedBox(width: 4),
                        Flexible(child: Text('${monster.name}$rateText')),
                      ],
                    ),
                  );
                }),
              ],

              // 3. Dungeon completions (with per hour estimates)
              if (changes.dungeonsCompleted.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.dungeonsCompleted.entries.map((entry) {
                  final dungeonId = entry.key;
                  final count = entry.value;
                  final dungeon = registries.dungeons.byId(dungeonId);
                  final rate = _perHour(count, duration);
                  final rateText = rate != null
                      ? ' (${_perHourString(rate)})'
                      : '';
                  final times = count == 1 ? 'time' : 'times';
                  return Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Text(
                      'Completed ${dungeon.name} $count $times$rateText',
                    ),
                  );
                }),
              ],

              // 4. Marks found (no per-hour estimate)
              if (changes.marksFound.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.marksFound.entries.map((entry) {
                  final familiarId = entry.key;
                  final count = entry.value;
                  // Get familiar name from item registry (marks are tracked by
                  // familiarId which matches the tablet product ID)
                  final item = registries.items.byId(familiarId);
                  return Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Text(
                      'Found $count Mark of ${item.name}',
                      style: const TextStyle(color: Style.successColor),
                    ),
                  );
                }),
              ],

              // Ancient Relics found.
              if (changes.relicsFound.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final relicId in changes.relicsFound)
                  Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Text(
                      'Found Ancient Relic: '
                      '${registries.ancientRelics.byId(relicId).name}',
                      style: const TextStyle(color: Style.successColor),
                    ),
                  ),
              ],

              // Gear that used its last charge.
              if (changes.outOfCharges.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final id in changes.outOfCharges)
                  Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Text(
                      '${registries.items.byId(id).name} ran out of charges',
                      style: const TextStyle(color: Style.warningColor),
                    ),
                  ),
              ],

              // Places discovered while exploring.
              if (changes.placesFound.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final poiId in changes.placesFound)
                  if (registries.cartography.poiById(poiId) case final poi?)
                    Padding(
                      padding: const EdgeInsets.only(left: 16, bottom: 4),
                      child: Text(
                        'Discovered ${poi.name}',
                        style: const TextStyle(color: Style.successColor),
                      ),
                    ),
              ],

              // 5. Items gained, by type (with per hour estimate)
              // Subtract foodEaten from inventoryChanges so food consumption
              // only appears in its dedicated section (section 9). If there
              // are other gains/losses for the same item, those still show.
              if (changes.inventoryChanges.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.inventoryChanges.entries.expand((entry) {
                  final itemId = entry.key;
                  // Subtract food eaten so it only shows in section 9.
                  final foodCount = changes.foodEaten.counts[itemId] ?? 0;
                  final itemCount = entry.value + foodCount;
                  if (itemCount == 0) return <Widget>[];

                  final item = registries.items.byId(itemId);
                  final gainedPerHour = timeAway.itemsGainedPerHour[itemId];
                  final consumedPerHour = timeAway.itemsConsumedPerHour[itemId];

                  final String prediction;
                  if (itemCount > 0 && gainedPerHour != null) {
                    prediction = ' (${formatCount(gainedPerHour.round())}/hr)';
                  } else if (itemCount < 0 && consumedPerHour != null) {
                    prediction =
                        ' (${formatCount(consumedPerHour.round())}/hr)';
                  } else {
                    prediction = '';
                  }

                  return [
                    ItemChangeRow(
                      item: item,
                      count: itemCount,
                      suffix: prediction,
                    ),
                  ];
                }),
              ],

              // 6. Currencies earned (by type)
              if (changes.currenciesGained.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.currenciesGained.entries.map((entry) {
                  final currency = entry.key;
                  final amount = entry.value;
                  final rate = _perHour(amount, duration);
                  final rateText = rate != null
                      ? ' (${_perHourString(rate)})'
                      : '';
                  final abbrev = currency.abbreviation;
                  final amountStr = signedCountString(amount);
                  return Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          amountStr,
                          style: const TextStyle(color: Style.successColor),
                        ),
                        const SizedBox(width: 4),
                        CachedImage(assetPath: currency.assetPath, size: 16),
                        const SizedBox(width: 4),
                        Flexible(child: Text('$abbrev$rateText')),
                      ],
                    ),
                  );
                }),
              ],

              // 7. Potions used (-Y per hour)
              if (changes.potionsUsed.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.potionsUsed.entries.map((entry) {
                  final potionId = entry.key;
                  final count = entry.value;
                  final potion = registries.items.byId(potionId);
                  final rate = _perHour(count, duration);
                  final rateText = rate != null
                      ? ' (${_perHourString(rate)})'
                      : '';
                  return ItemChangeRow(
                    item: potion,
                    count: -count,
                    suffix: rateText,
                  );
                }),
              ],

              // 8. Summoning tablets used, by type (no per hour)
              if (changes.tabletsUsed.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.tabletsUsed.entries.map((entry) {
                  final tabletId = entry.key;
                  final count = entry.value;
                  final tablet = registries.items.byId(tabletId);
                  return ItemChangeRow(item: tablet, count: -count);
                }),
              ],

              // 9. Food eaten, by type (per hour estimate)
              if (changes.foodEaten.isNotEmpty) ...[
                const SizedBox(height: 8),
                ...changes.foodEaten.entries.map((entry) {
                  final foodId = entry.key;
                  final count = entry.value;
                  final food = registries.items.byId(foodId);
                  final rate = _perHour(count, duration);
                  final rateText = rate != null
                      ? ' (${_perHourString(rate)})'
                      : '';
                  return ItemChangeRow(
                    item: food,
                    count: -count,
                    suffix: rateText,
                  );
                }),
              ],

              // 10. Pending loot to collect (aggregated by item type)
              if (timeAway.pendingLoot.isNotEmpty) ...[
                const SizedBox(height: 8),
                // Aggregate stacks by item type
                ...() {
                  final totals = <MelvorId, (Item, int)>{};
                  for (final stack in timeAway.pendingLoot.stacks) {
                    final existing = totals[stack.item.id];
                    if (existing != null) {
                      totals[stack.item.id] = (
                        stack.item,
                        existing.$2 + stack.count,
                      );
                    } else {
                      totals[stack.item.id] = (stack.item, stack.count);
                    }
                  }
                  return totals.values.map((entry) {
                    final (item, count) = entry;
                    return Padding(
                      padding: const EdgeInsets.only(left: 16, bottom: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('You have '),
                          Text(
                            '$count',
                            style: const TextStyle(color: Style.successColor),
                          ),
                          const SizedBox(width: 4),
                          ItemImage(item: item, size: 16),
                          const SizedBox(width: 4),
                          Flexible(child: Text('${item.name} to loot')),
                        ],
                      ),
                    );
                  });
                }(),
              ],

              // 11. Items lost from loot overflow
              if (changes.lostFromLoot.isNotEmpty) ...[
                const SizedBox(height: 16),
                ...changes.lostFromLoot.entries.map((entry) {
                  final item = registries.items.byId(entry.key);
                  final count = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(left: 16, bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('You looted '),
                        Text(
                          '$count',
                          style: const TextStyle(color: Style.warningColor),
                        ),
                        const SizedBox(width: 4),
                        ItemImage(item: item, size: 16),
                        const SizedBox(width: 4),
                        const Flexible(
                          child: Text('but your loot box was full :('),
                        ),
                      ],
                    ),
                  );
                }),
              ],

              // Dropped items
              if (changes.droppedItems.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text(
                  'Dropped items (inventory full):',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Style.warningColor,
                  ),
                ),
                ...changes.droppedItems.entries.map((entry) {
                  final item = registries.items.byId(entry.key);
                  return ItemChangeRow(item: item, count: -entry.value);
                }),
              ],

              // Deaths
              if (changes.deathCount > 0) ...[
                const SizedBox(height: 16),
                Text(
                  changes.deathCount == 1
                      ? 'You died!'
                      : 'You died ${changes.deathCount} times!',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Style.errorColor,
                  ),
                ),
                if (changes.lostOnDeath.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(left: 16, top: 4),
                    child: Text('Luck was on your side. You lost nothing.'),
                  )
                else
                  ...changes.lostOnDeath.entries.map((entry) {
                    final item = registries.items.byId(entry.key);
                    return ItemChangeRow(item: item, count: -entry.value);
                  }),
              ],

              // Empty state
              if (changes.isEmpty) ...[const Text('Nothing new happened.')],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('OK'),
        ),
      ],
    );
  }
}
