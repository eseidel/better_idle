import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/style.dart';

/// Lists the item synergies the equipped gear currently completes, with what
/// each one grants. Shows nothing when no synergy is active.
class ActiveItemSynergies extends StatelessWidget {
  const ActiveItemSynergies({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final synergies = state.activeItemSynergies;
    if (synergies.isEmpty) return const SizedBox.shrink();

    final registries = state.registries;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Item Synergies',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          for (final synergy in synergies)
            _SynergyTile(
              name: synergy.name(registries.items.byId),
              effects: [
                ...registries.modifierMetadata.describeModifiers(
                  synergy.modifiers,
                  numberMultiplier: state.numberMultiplier,
                ),
                ..._statLines(synergy.equipmentStats),
              ],
            ),
        ],
      ),
    );
  }

  static List<String> _statLines(EquipmentStats stats) => [
    for (final stat in EquipmentStatModifier.values)
      if (stats.getAsModifier(stat) case final value?)
        '${value > 0 ? '+' : ''}$value ${stat.displayName}',
  ];
}

class _SynergyTile extends StatelessWidget {
  const _SynergyTile({required this.name, required this.effects});

  final String name;
  final List<String> effects;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: const TextStyle(color: Style.successColor)),
          for (final effect in effects)
            Text(
              effect,
              style: const TextStyle(
                fontSize: 12,
                color: Style.textColorSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
