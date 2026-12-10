import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Shows a dialog displaying the equipment stats for an item.
void showEquipmentStatsDialog(BuildContext context, Item item) {
  showDialog<void>(
    context: context,
    builder: (_) => EquipmentStatsDialog(item: item),
  );
}

/// One stat row: the item's own value and how wearing it would change the
/// player's total (null when nothing is compared).
typedef _StatRow = ({EquipmentStatModifier stat, int value, int? change});

/// A dialog that displays equipment stats organized into three cards:
/// item info, offensive stats, and defensive stats.
///
/// Each stat also shows how the player's totals would change if the item
/// replaced what the selected equipment set wears in its slot (Melvor's
/// `viewItemStats` comparison), so choosing gear needs no note-taking.
class EquipmentStatsDialog extends StatelessWidget {
  const EquipmentStatsDialog({required this.item, super.key});

  final Item item;

  /// The slot to compare against: the one [item] is worn in, else its first
  /// unlocked slot (Melvor compares with `validSlots[0]`).
  static EquipmentSlot? compareSlotFor(GlobalState state, Item item) {
    final slots = item.validSlots.where(state.isSlotUnlocked).toList();
    for (final slot in slots) {
      if (state.equipment.gearInSlot(slot) == item) return slot;
    }
    return slots.firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final stats = item.equipmentStats;
    final slot = compareSlotFor(state, item);
    final changes = slot == null
        ? null
        : state.equipment.statChangesIfEquipped(item, slot);
    final isWorn = slot != null && state.equipment.gearInSlot(slot) == item;
    final sets = state.equipmentSets;
    final inSet = state.equipmentSetCount > 1
        ? ' in ${sets.nameOf(sets.selected)}'
        : '';

    final offensiveStats = <_StatRow>[];
    final defensiveStats = <_StatRow>[];
    for (final stat in EquipmentStatModifier.values) {
      final value = stats.valueOf(stat);
      final change = changes?[stat];
      if (value == 0 && change == null) continue;
      final row = (stat: stat, value: value, change: change);
      (stat.isOffensive ? offensiveStats : defensiveStats).add(row);
    }

    return AlertDialog(
      title: Text(item.name),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (slot != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    isWorn ? 'Worn$inSet' : 'Change if worn$inSet',
                    style: const TextStyle(color: Style.textColorSecondary),
                  ),
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ItemInfoCard(item: item),
                    const SizedBox(width: 8),
                    _StatsCard(title: 'Offensive Stats', stats: offensiveStats),
                    const SizedBox(width: 8),
                    _StatsCard(title: 'Defensive Stats', stats: defensiveStats),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _ItemInfoCard extends StatelessWidget {
  const _ItemInfoCard({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final modifierDescriptions = state.registries.modifierMetadata
        .describeModifiers(
          item.modifiers,
          numberMultiplier: state.numberMultiplier,
        );

    return SizedBox(
      width: 180,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              ItemImage(item: item, size: 64),
              if (modifierDescriptions.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final desc in modifierDescriptions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      desc,
                      style: TextStyle(
                        fontSize: 12,
                        color: Style.textColorSuccess,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.title, required this.stats});

  final String title;
  final List<_StatRow> stats;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              if (stats.isEmpty)
                const Text(
                  'None',
                  style: TextStyle(color: Style.textColorSecondary),
                )
              else
                for (final row in stats)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            row.stat.displayName,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Style.textColorSecondary,
                            ),
                          ),
                        ),
                        Text(
                          _format(row.stat, row.value),
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        if (row.change case final change?) ...[
                          const SizedBox(width: 4),
                          Text(
                            _formatChange(row.stat, change),
                            key: ValueKey('stat-change-${row.stat.name}'),
                            style: TextStyle(
                              fontSize: 12,
                              color: _isBetter(row.stat, change)
                                  ? Style.textColorSuccess
                                  : Style.textColorError,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

String _seconds(int ms) {
  final text = (ms / 1000).toStringAsFixed(2);
  return '${text.replaceFirst(RegExp(r'\.?0+$'), '')}s';
}

/// An item's value for [stat]; attack speed reads as seconds.
String _format(EquipmentStatModifier stat, int value) =>
    stat == EquipmentStatModifier.equipmentAttackSpeed
    ? _seconds(value)
    : '$value';

/// A signed change in [stat], e.g. "+3" or "-1.2s".
String _formatChange(EquipmentStatModifier stat, int change) {
  final sign = change > 0 ? '+' : '-';
  final magnitude = change.abs();
  return stat == EquipmentStatModifier.equipmentAttackSpeed
      ? '$sign${_seconds(magnitude)}'
      : '$sign$magnitude';
}

/// Whether [change] helps the player: more of every stat, except attack
/// speed, where less time between attacks is better.
bool _isBetter(EquipmentStatModifier stat, int change) =>
    stat == EquipmentStatModifier.equipmentAttackSpeed
    ? change < 0
    : change > 0;
