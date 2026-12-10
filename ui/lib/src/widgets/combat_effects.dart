import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/style.dart';

/// The combat effects on one combatant: an icon per effect with its turns
/// or stacks, and its name on hover or long press. Empty when none.
class ActiveEffectsRow extends StatelessWidget {
  const ActiveEffectsRow({
    required this.effects,
    required this.registry,
    super.key,
  });

  final CombatantEffects effects;
  final CombatEffectRegistry registry;

  @override
  Widget build(BuildContext context) {
    final displays = EffectDisplay.of(effects, registry);
    if (displays.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final display in displays) _EffectChip(display: display),
        ],
      ),
    );
  }
}

class _EffectChip extends StatelessWidget {
  const _EffectChip({required this.display});

  final EffectDisplay display;

  @override
  Widget build(BuildContext context) {
    final count = display.count;
    return Tooltip(
      message: display.effect.name,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CachedImage(assetPath: display.effect.media, size: 24),
          if (count != null)
            Padding(
              padding: const EdgeInsets.only(left: 2),
              child: Text(
                '$count',
                style: const TextStyle(
                  fontSize: 12,
                  color: Style.textColorSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A monster's passives by name, with their description on hover.
class MonsterPassivesRow extends StatelessWidget {
  const MonsterPassivesRow({required this.passives, super.key});

  final List<CombatPassive> passives;

  @override
  Widget build(BuildContext context) {
    if (passives.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final passive in passives)
            Tooltip(
              message: passive.description ?? passive.name,
              child: Chip(
                label: Text(passive.name),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }
}
