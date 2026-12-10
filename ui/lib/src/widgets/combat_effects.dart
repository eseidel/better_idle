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

/// The special attack a combatant is making ("Flurry 2/5") or made last
/// ("Used Flurry"). Empty after a normal attack.
class SpecialAttackLabel extends StatelessWidget {
  const SpecialAttackLabel({
    required this.progress,
    required this.registry,
    super.key,
  });

  final SpecialAttackProgress? progress;
  final CombatEffectRegistry registry;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    if (progress == null) return const SizedBox.shrink();
    final attack = registry.attack(progress.attackId);
    final text = progress.continues
        ? '${attack.name} ${progress.hitsDone}/${attack.attackCount}'
        : 'Used ${attack.name}';
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: Style.textColorSecondary,
        ),
      ),
    );
  }
}

/// A monster's special attacks by name, with their chance on hover.
class MonsterSpecialAttacksRow extends StatelessWidget {
  const MonsterSpecialAttacksRow({required this.attacks, super.key});

  final AttackSelection attacks;

  @override
  Widget build(BuildContext context) {
    if (!attacks.hasSpecials) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final (:attack, :chance) in attacks.attacks)
            if (!attack.isNormal)
              Tooltip(
                message: '${attack.name}: ${_percent(chance)} chance',
                child: Chip(
                  avatar: const Icon(Icons.flash_on, size: 16),
                  label: Text(attack.name),
                  visualDensity: VisualDensity.compact,
                ),
              ),
        ],
      ),
    );
  }

  static String _percent(num chance) => chance == chance.roundToDouble()
      ? '${chance.round()}%'
      : '${chance.toStringAsFixed(1)}%';
}
