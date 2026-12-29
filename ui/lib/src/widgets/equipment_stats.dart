import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/style.dart';

/// One stat row: the item's own value and how wearing it would change the
/// player's total (null when nothing is compared).
typedef _StatRow = ({EquipmentStatModifier stat, int value, int? change});

/// An item's equipment stats, on its item sheet.
///
/// Each stat also shows how the player's totals would change if the item
/// replaced what the selected equipment set wears in its slot (Melvor's
/// `viewItemStats` comparison), so choosing gear needs no note-taking.
class EquipmentStatsSection extends StatelessWidget {
  const EquipmentStatsSection({required this.item, super.key});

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

    if (offensiveStats.isEmpty && defensiveStats.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Stats', style: Theme.of(context).textTheme.titleMedium),
          if (slot != null)
            Text(
              isWorn ? 'Worn$inSet' : 'Change if worn$inSet',
              style: const TextStyle(color: Style.textColorSecondary),
            ),
          if (offensiveStats.isNotEmpty)
            _StatGroup(title: 'Offensive', stats: offensiveStats),
          if (defensiveStats.isNotEmpty)
            _StatGroup(title: 'Defensive', stats: defensiveStats),
        ],
      ),
    );
  }
}

class _StatGroup extends StatelessWidget {
  const _StatGroup({required this.title, required this.stats});

  final String title;
  final List<_StatRow> stats;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          for (final row in stats)
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    row.stat.displayName,
                    style: const TextStyle(color: Style.textColorSecondary),
                  ),
                ),
                Text(
                  _format(row.stat, row.value),
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                if (row.change case final change?)
                  Text(
                    _formatChange(row.stat, change),
                    key: ValueKey('stat-change-${row.stat.name}'),
                    style: TextStyle(
                      color: _isBetter(row.stat, change)
                          ? Style.textColorSuccess
                          : Style.textColorError,
                    ),
                  ),
              ],
            ),
        ],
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
