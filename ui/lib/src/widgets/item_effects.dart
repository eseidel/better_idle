import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/description_text.dart';
import 'package:ui/src/widgets/style.dart';

/// What an item is and does: its description, or its modifiers when it has
/// none (a description already says what they do), then its special attacks.
class ItemEffects extends StatelessWidget {
  const ItemEffects({required this.item, super.key});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final registries = state.registries;
    final numberMultiplier = state.numberMultiplier;
    List<String> describe(ModifierDataSet modifiers) => registries
        .modifierMetadata
        .describeModifiers(modifiers, numberMultiplier: numberMultiplier);

    // A few descriptions are templates; their modifiers say the same.
    final description = switch (item.description) {
      final text? when !text.contains(r'${') => text,
      _ => null,
    };
    final style = Theme.of(context).textTheme.bodyMedium;
    final effectStyle = style?.copyWith(color: Style.textColorSuccess);
    final lines = [
      if (description != null)
        Text.rich(descriptionSpan(description), style: style)
      else ...[
        for (final line in describe(item.modifiers))
          Text(line, style: effectStyle),
        for (final line in describe(item.enemyModifiers))
          Text('Enemy: $line', style: effectStyle),
      ],
      for (final (:attackId, :chance) in item.specialAttacks)
        if (registries.combatEffects.attack(attackId) case final attack)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${attack.name} (${chance ?? attack.defaultChance}%): ',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                TextSpan(
                  text: describeSpecialAttack(
                    attack,
                    effects: registries.combatEffects,
                    modifierMetadata: registries.modifierMetadata,
                    numberMultiplier: numberMultiplier,
                  ),
                ),
              ],
            ),
            style: style,
          ),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: lines,
      ),
    );
  }
}
