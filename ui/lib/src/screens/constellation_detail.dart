import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/action_grid.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/item_count_badge_cell.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

/// The route of [action]'s detail page. The full id keeps the namespace,
/// so abyssal constellations (melvorItA) resolve too.
String constellationPath(AstrologyAction action) =>
    '/astrology/${Uri.encodeComponent(action.id.localId.fullId)}';

/// Detail page for a constellation, showing study action and modifier shop.
class ConstellationDetailPage extends StatelessWidget {
  const ConstellationDetailPage({required this.constellationId, super.key});

  final MelvorId constellationId;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final action = state.registries.astrology.byId(constellationId);
    if (action == null) {
      return const Scaffold(
        body: Center(child: Text('Constellation not found')),
      );
    }

    final actionState = state.actionState(action.id);
    final canStart = state.canStartAction(action);
    final isRunning = state.isActionActive(action);
    final isStunned = state.isStunned;
    final canToggle = (canStart || isRunning) && !isStunned;

    return GameScaffold(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => context.go('/astrology'),
            child: Text(
              'Astrology',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ),
          const Text(' > '),
          Flexible(child: Text(action.name, overflow: TextOverflow.ellipsis)),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ConstellationHeader(action: action),
            const SizedBox(height: 16),
            _StudyButton(
              action: action,
              canToggle: canToggle,
              isRunning: isRunning,
            ),
            const SizedBox(height: 8),
            ActionProgressBar(action: action),
            const SizedBox(height: 8),
            MasteryProgressCell(masteryXp: actionState.masteryXp),
            const SizedBox(height: 24),
            _StardustInventory(action: action),
            const SizedBox(height: 24),
            _ModifierShop(action: action),
          ],
        ),
      ),
    );
  }
}

class _ConstellationHeader extends StatelessWidget {
  const _ConstellationHeader({required this.action});

  final AstrologyAction action;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            CachedImage(assetPath: action.media, size: 64),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    action.name,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  if (action.skillIds.isNotEmpty)
                    Row(
                      children: [
                        Text(
                          'Affects: ',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        ...action.skillIds
                            .where(
                              (MelvorId id) =>
                                  Skill.values.any((s) => s.id == id),
                            )
                            .map((MelvorId skillId) {
                              final skill = Skill.fromId(skillId);
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: SkillImage(skill: skill, size: 20),
                              );
                            }),
                      ],
                    ),
                  const SizedBox(height: 8),
                  XpBadgesRow(
                    action: action,
                    inradius: TextBadgeCell.smallInradius,
                    trailing: DurationBadgeCell(
                      seconds: action.minDuration.inSeconds,
                      inradius: TextBadgeCell.smallInradius,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudyButton extends StatelessWidget {
  const _StudyButton({
    required this.action,
    required this.canToggle,
    required this.isRunning,
  });

  final AstrologyAction action;
  final bool canToggle;
  final bool isRunning;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: canToggle
          ? () => context.dispatch(ToggleActionAction(action: action))
          : null,
      icon: Icon(isRunning ? Icons.stop : Icons.play_arrow),
      label: Text(isRunning ? 'Stop Studying' : 'Study Constellation'),
      style: ElevatedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
        backgroundColor: isRunning ? Style.activeColor : null,
      ),
    );
  }
}

class _StardustInventory extends StatelessWidget {
  const _StardustInventory({required this.action});

  final AstrologyAction action;

  @override
  Widget build(BuildContext context) {
    final state = context.state;

    // Build a map of stardust item IDs to inventory counts
    final stardustItems = <MelvorId, int>{};
    for (final itemId in action.stardustIds) {
      final item = state.registries.items.byId(itemId);
      stardustItems[itemId] = state.inventory.countOfItem(item);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your Stardust',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: stardustItems.entries.map((entry) {
                final item = state.registries.items.byId(entry.key);
                return ItemCountBadgeCell(item: item, count: entry.value);
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModifierShop extends StatelessWidget {
  const _ModifierShop({required this.action});

  final AstrologyAction action;

  @override
  Widget build(BuildContext context) {
    final sections = [
      for (final type in AstrologyModifierType.values)
        if (action.modifiersOf(type).isNotEmpty) action.modifiersOf(type),
    ];
    if (sections.isEmpty) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Constellation Modifiers',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            for (final (i, modifiers) in sections.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              _ModifierSection(
                modifiers: modifiers,
                constellationId: action.id.localId,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModifierSection extends StatelessWidget {
  const _ModifierSection({
    required this.modifiers,
    required this.constellationId,
  });

  final List<AstrologyModifier> modifiers;
  final MelvorId constellationId;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: modifiers.asMap().entries.map((entry) {
        return _ModifierRow(
          modifier: entry.value,
          modifierIndex: entry.key,
          constellationId: constellationId,
        );
      }).toList(),
    );
  }
}

class _ModifierRow extends StatelessWidget {
  const _ModifierRow({
    required this.modifier,
    required this.modifierIndex,
    required this.constellationId,
  });

  final AstrologyModifier modifier;
  final int modifierIndex;
  final MelvorId constellationId;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final constellationState = state.astrology.stateFor(constellationId);
    final currentLevel = constellationState.levelFor(
      modifier.type,
      modifierIndex,
    );
    final isMaxed = currentLevel >= modifier.maxCount;
    final constellation = state.registries.astrology.byId(constellationId)!;
    final cost = state.astrologyUpgradeCost(
      constellation,
      modifier,
      currentLevel,
    );
    final masteryLocked =
        state.actionState(constellation.id).masteryLevel <
        modifier.unlockMasteryLevel;
    final unmetRequirements = [
      for (final req in modifier.otherRequirements)
        if (!req.isMet(state)) req,
    ];
    final locked = masteryLocked || unmetRequirements.isNotEmpty;

    final canPurchase = state.canPurchaseAstrologyModifier(
      constellationId: constellationId,
      modifierType: modifier.type,
      modifierIndex: modifierIndex,
    );

    // Get currency item for display
    final currencyItem = state.registries.items.byId(
      modifier.type.currencyItemId,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Style.cellBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: locked
            ? Border.all(color: Colors.grey.withValues(alpha: 0.3))
            : null,
      ),
      child: Row(
        children: [
          CachedImage(
            assetPath: switch (modifier.type) {
              AstrologyModifierType.standard =>
                'assets/media/skills/astrology/star_standard.png',
              AstrologyModifierType.unique =>
                'assets/media/skills/astrology/star_unique.png',
              AstrologyModifierType.abyssal =>
                'assets/media/skills/astrology/star_abyssal.png',
            },
            size: 24,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (masteryLocked)
                  Row(
                    children: [
                      Text(
                        'Requires ',
                        style: TextStyle(color: Style.textColorMuted),
                      ),
                      const CachedImage(
                        assetPath: 'assets/media/main/mastery_header.png',
                        size: 16,
                      ),
                      Text(
                        ' Mastery Level ${modifier.unlockMasteryLevel} for ',
                        style: TextStyle(color: Style.textColorMuted),
                      ),
                      CachedImage(assetPath: constellation.media, size: 16),
                      Text(
                        ' ${constellation.name}',
                        style: TextStyle(color: Style.textColorMuted),
                      ),
                    ],
                  ),
                if (unmetRequirements.isNotEmpty)
                  UnmetRequirements(
                    requirements: unmetRequirements,
                    registries: state.registries,
                  ),
                if (!locked)
                  ...modifier
                      .formatDescriptionLines(
                        state.registries.modifierMetadata,
                        currentLevel: currentLevel,
                        numberMultiplier: state.numberMultiplier,
                      )
                      .map(Text.new),
                const SizedBox(height: 4),
                _LevelIndicator(current: currentLevel, max: modifier.maxCount),
              ],
            ),
          ),
          if (!isMaxed && !locked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ItemImage(item: currencyItem, size: 20),
                    const SizedBox(width: 4),
                    Text(
                      '$cost',
                      style: TextStyle(
                        color: canPurchase ? null : Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 60,
                      child: ElevatedButton(
                        onPressed: canPurchase
                            ? () => context.dispatch(
                                PurchaseAstrologyModifierAction(
                                  constellationId: constellationId,
                                  modifierType: modifier.type,
                                  modifierIndex: modifierIndex,
                                ),
                              )
                            : null,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Buy'),
                      ),
                    ),
                  ],
                ),
                Text(
                  modifier.formatIncrementDescription(
                    state.registries.modifierMetadata,
                    numberMultiplier: state.numberMultiplier,
                  ),
                  style: TextStyle(color: Style.textColorMuted, fontSize: 12),
                ),
              ],
            ),
          if (isMaxed)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'MAX',
                style: TextStyle(
                  color: Colors.green,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LevelIndicator extends StatelessWidget {
  const _LevelIndicator({required this.current, required this.max});

  final int current;
  final int max;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(max, (index) {
        final isFilled = index < current;
        return Container(
          width: 12,
          height: 12,
          margin: const EdgeInsets.only(right: 2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isFilled
                ? Style.activeColor
                : Colors.grey.withValues(alpha: 0.3),
            border: Border.all(
              color: isFilled
                  ? Style.activeColor
                  : Colors.grey.withValues(alpha: 0.5),
            ),
          ),
        );
      }),
    );
  }
}
