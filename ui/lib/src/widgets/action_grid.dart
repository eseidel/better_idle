import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/constellation_detail.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/tweened_progress_indicator.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

class ActionGrid extends StatelessWidget {
  const ActionGrid({
    required this.actions,
    required this.scrollPreferenceKey,
    super.key,
    this.cellSize = const Size(300, 150),
  });

  final List<SkillAction> actions;

  /// The `UiPreferences` key the scroll offset is remembered under.
  final String scrollPreferenceKey;
  final Size cellSize;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: RememberedScroll(
          preferenceKey: scrollPreferenceKey,
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: actions.map((action) {
                final progressTicks = context.state.activeProgress(action);
                final actionState = context.state.actionState(action.id);
                return SizedBox(
                  width: cellSize.width,
                  height: cellSize.height,
                  child: switch (action) {
                    WoodcuttingTree() => WoodcuttingActionCell(
                      action: action,
                      actionState: actionState,
                    ),
                    MiningAction() => MiningActionCell(
                      action: action,
                      actionState: actionState,
                    ),
                    AstrologyAction() => AstrologyActionCell(
                      action: action,
                      actionState: actionState,
                    ),
                    _ => ActionCell(
                      action: action,
                      actionState: actionState,
                      progressTicks: progressTicks,
                    ),
                  },
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// Shared Helper Widgets
// ============================================================================

/// A short label for what still locks [action] ([GlobalState.actionLock]):
/// its skill level, abyssal level, (Dragonite) total Mining mastery, or
/// the realm it is in.
String levelRequirementText(GlobalState state, Masterable action) =>
    switch (state.actionLock(action)) {
      null => 'Level ${action.unlockLevel}',
      SkillLevelLock(:final level) => 'Level $level',
      AbyssalLevelLock(:final level) => 'Abyssal Level $level',
      TotalMasteryLock(:final level) => 'Total Mastery $level',
      RealmLock(:final realm) =>
        state.registries.realms[realm]?.name ?? realm.name,
    };

/// Common container for locked action cells.
class LockedActionCell extends StatelessWidget {
  const LockedActionCell({
    required this.action,
    required this.imageAsset,
    this.hasBorder = false,
    super.key,
  });

  final Masterable action;
  final String imageAsset;
  final bool hasBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Style.cellBackgroundColorLocked,
        border: hasBorder ? Border.all(color: Style.textColorSecondary) : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('Locked'),
          const SizedBox(height: 8),
          CachedImage(assetPath: imageAsset, size: Style.featuredImageSize),
          const SizedBox(height: 8),
          LockedLevelBadge(label: levelRequirementText(context.state, action)),
        ],
      ),
    );
  }
}

/// Common container for unlocked action cells.
class UnlockedActionCell extends StatelessWidget {
  const UnlockedActionCell({
    required this.action,
    required this.onTap,
    required this.child,
    this.isDepleted = false,
    this.hasBorder = true,
    super.key,
  });

  final SkillAction action;
  final VoidCallback? onTap;
  final Widget child;
  final bool isDepleted;
  final bool hasBorder;

  @override
  Widget build(BuildContext context) {
    final isStunned = context.state.isStunned;
    final isRunning = context.state.isActionActive(action);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isStunned
              ? Style.cellBackgroundColorStunned
              : isDepleted
              ? Style.cellBackgroundColorDepleted
              : Style.cellBackgroundColor,
          // A running action is outlined in green, whatever [hasBorder].
          border: isStunned && hasBorder
              ? Border.all(color: Style.activeColor)
              : isRunning
              ? Border.all(color: Style.successColor, width: 2)
              : hasBorder
              ? Border.all(color: Style.textColorSecondary)
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: child,
      ),
    );
  }
}

/// Stunned indicator text shown at top of action cells.
class StunnedIndicator extends StatelessWidget {
  const StunnedIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    if (!context.state.isStunned) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Stunned',
          style: TextStyle(
            color: Style.textColorWarning,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Action progress bar for skill actions.
class ActionProgressBar extends StatelessWidget {
  const ActionProgressBar({
    required this.action,
    this.height = 8.0,
    this.disableWhenDepleted = false,
    super.key,
  });

  final SkillAction action;
  final double height;
  final bool disableWhenDepleted;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isRunning = state.isActionActive(action);
    final isPlayerActive = state.isPlayerActive;

    return TweenedProgressIndicator(
      progress: isRunning
          ? state.activeActivity!.toProgressAt(state.updatedAt)
          : ProgressAt.zero(state.updatedAt),
      animate: isRunning && isPlayerActive && !disableWhenDepleted,
      height: height,
    );
  }
}

// ============================================================================
// Action Cells
// ============================================================================

class WoodcuttingActionCell extends StatelessWidget {
  const WoodcuttingActionCell({
    required this.action,
    required this.actionState,
    super.key,
  });

  final WoodcuttingTree action;
  final ActionState actionState;

  @override
  Widget build(BuildContext context) {
    final isUnlocked = context.state.meetsLevelRequirements(action);

    if (!isUnlocked) {
      return LockedActionCell(
        action: action,
        imageAsset: 'assets/media/skills/woodcutting/woodcutting.png',
      );
    }
    return _buildUnlocked(context);
  }

  Widget _buildUnlocked(BuildContext context) {
    final state = context.state;
    final labelStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold);
    final canStart = state.canStartAction(action);
    final isRunning = state.isActionActive(action);
    final isStunned = state.isStunned;
    final canToggle = (canStart || isRunning) && !isStunned;

    return UnlockedActionCell(
      action: action,
      hasBorder: false,
      onTap: canToggle
          ? () => context.dispatch(ToggleActionAction(action: action))
          : null,
      child: Column(
        children: [
          const StunnedIndicator(),
          const Text('Cut'),
          Text(action.name, style: labelStyle),
          const SizedBox(height: 4),
          XpBadgesRow(
            action: action,
            inradius: TextBadgeCell.smallInradius,
            trailing: DurationBadgeCell(
              seconds: action.minDuration.inSeconds,
              inradius: TextBadgeCell.smallInradius,
            ),
          ),
          const SizedBox(height: 4),
          CachedImage(assetPath: action.media, size: Style.featuredImageSize),
          const Spacer(),
          ActionProgressBar(action: action),
          const SizedBox(height: 8),
          MasteryProgressCell(masteryXp: actionState.masteryXp),
        ],
      ),
    );
  }
}

class MiningActionCell extends StatelessWidget {
  const MiningActionCell({
    required this.action,
    required this.actionState,
    super.key,
  });

  final MiningAction action;
  final ActionState actionState;

  @override
  Widget build(BuildContext context) {
    final isUnlocked = context.state.meetsLevelRequirements(action);

    if (!isUnlocked) {
      return LockedActionCell(
        action: action,
        imageAsset: 'assets/media/skills/mining/mining.png',
        hasBorder: true,
      );
    }
    return _buildUnlocked(context);
  }

  Widget _buildUnlocked(BuildContext context) {
    final state = context.state;
    final labelStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold);
    final actionState = state.actionState(action.id);
    final canStart = state.canStartAction(action);
    final isRunning = state.isActionActive(action);
    final isStunned = state.isStunned;

    final miningState = state.miningState.rockState(action.id.localId);
    final maxHp = state.miningRockMaxHp(action);
    final currentHp = state.miningRockCurrentHp(action);

    Duration? respawnTimeRemaining;
    final respawnTicks = miningState.respawnTicksRemaining;
    if (respawnTicks != null && respawnTicks > 0) {
      respawnTimeRemaining = Duration(
        milliseconds: respawnTicks * tickDuration.inMilliseconds,
      );
    }

    final isDepleted = respawnTimeRemaining != null;
    final canToggle = (canStart || isRunning) && !isStunned && !isDepleted;

    return UnlockedActionCell(
      action: action,
      isDepleted: isDepleted,
      onTap: canToggle
          ? () => context.dispatch(ToggleActionAction(action: action))
          : null,
      child: Column(
        children: [
          const StunnedIndicator(),
          const Text('Mine'),
          Text(action.name, style: labelStyle),
          const SizedBox(height: 4),
          RockTypeBadge(rockType: action.rockType),
          const SizedBox(height: 4),
          XpBadgesRow(
            action: action,
            inradius: TextBadgeCell.smallInradius,
            trailing: DurationBadgeCell(
              seconds: action.minDuration.inSeconds,
              inradius: TextBadgeCell.smallInradius,
            ),
          ),
          const SizedBox(height: 4),
          CachedImage(assetPath: action.media, size: Style.featuredImageSize),
          const SizedBox(height: 4),
          if (respawnTimeRemaining case final respawnTime?) ...[
            Text(
              'Respawning in ${respawnTime.inSeconds}s',
              style: TextStyle(color: Style.textColorMuted),
            ),
            TweenedProgressIndicator(
              progress: ProgressAt(
                lastUpdateTime: context.state.updatedAt,
                progressTicks: action.respawnTicks - (respawnTicks ?? 0),
                totalTicks: action.respawnTicks,
              ),
              animate: true,
              backgroundColor: Style.progressBackgroundColor,
              color: Style.progressForegroundColorMuted,
            ),
          ] else if (action.isVein)
            // A vein has only the HP found for it: no max, no respawn.
            Text(
              currentHp > 0 ? 'Vein: $currentHp HP' : 'No vein found',
              style: currentHp > 0
                  ? null
                  : TextStyle(color: Style.textColorMuted),
            )
          else ...[
            Text('$currentHp / $maxHp'),
            LinearProgressIndicator(
              value: currentHp / maxHp,
              backgroundColor: Style.progressBackgroundColor,
              color: Style.progressForegroundColor,
            ),
          ],
          const SizedBox(height: 4),
          ActionProgressBar(
            action: action,
            height: 16,
            disableWhenDepleted: isDepleted,
          ),
          const SizedBox(height: 8),
          MasteryProgressCell(masteryXp: actionState.masteryXp),
        ],
      ),
    );
  }
}

class AstrologyActionCell extends StatelessWidget {
  const AstrologyActionCell({
    required this.action,
    required this.actionState,
    super.key,
  });

  final AstrologyAction action;
  final ActionState actionState;

  @override
  Widget build(BuildContext context) {
    final isUnlocked = context.state.meetsLevelRequirements(action);

    if (!isUnlocked) {
      return LockedActionCell(action: action, imageAsset: action.media);
    }
    return _buildUnlocked(context);
  }

  Widget _buildUnlocked(BuildContext context) {
    final state = context.state;
    final labelStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold);
    final actionState = state.actionState(action.id);
    final isRunning = state.isActionActive(action);
    final canToggle =
        (state.canStartAction(action) || isRunning) && !state.isStunned;

    // The stardust this constellation can find.
    final stardustDrops = state.registries.drops.astrologyDrops(action);

    // Tapping studies, like every other skill's cell; the modifier shop
    // is one tap away on the button beside the name.
    return UnlockedActionCell(
      action: action,
      hasBorder: false,
      onTap: canToggle
          ? () => context.dispatch(ToggleActionAction(action: action))
          : null,
      child: Column(
        children: [
          const StunnedIndicator(),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  action.name,
                  style: labelStyle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.auto_awesome, size: 18),
                tooltip: 'Modifiers',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () => context.go(constellationPath(action)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          CachedImage(assetPath: action.media, size: 48),
          const SizedBox(height: 4),
          // Show affected skills
          if (action.skillIds.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: action.skillIds
                  .where((id) => Skill.values.any((s) => s.id == id))
                  .map((skillId) {
                    final skill = Skill.fromId(skillId);
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: SkillImage(skill: skill, size: 20),
                    );
                  })
                  .toList(),
            ),
          const SizedBox(height: 4),
          // Show XP badges and duration
          XpBadgesRow(
            action: action,
            inradius: TextBadgeCell.smallInradius,
            trailing: DurationBadgeCell(
              seconds: action.minDuration.inSeconds,
              inradius: TextBadgeCell.smallInradius,
            ),
          ),
          const SizedBox(height: 4),
          // Show potential drops
          if (stardustDrops.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: stardustDrops.map((drop) {
                final item = state.registries.items.byId(drop.itemId);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: ItemImage(item: item, size: 20),
                );
              }).toList(),
            ),
          const Spacer(),
          if (isRunning) ActionProgressBar(action: action),
          const SizedBox(height: 4),
          MasteryProgressCell(masteryXp: actionState.masteryXp),
        ],
      ),
    );
  }
}

class ActionCell extends StatelessWidget {
  const ActionCell({
    required this.action,
    required this.actionState,
    required this.progressTicks,
    super.key,
  });

  final SkillAction action;
  final ActionState actionState;
  final int? progressTicks;

  @override
  Widget build(BuildContext context) {
    final isUnlocked = context.state.meetsLevelRequirements(action);

    if (!isUnlocked) {
      return _buildLocked(context);
    }
    return _buildUnlocked(context);
  }

  Widget _buildLocked(BuildContext context) {
    // Generic fallback for actions without a media asset
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Style.cellBackgroundColorLocked,
        border: Border.all(color: Style.textColorSecondary),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('Locked'),
          Text(levelRequirementText(context.state, action)),
        ],
      ),
    );
  }

  Widget _buildUnlocked(BuildContext context) {
    final state = context.state;
    final labelStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold);
    final actionState = state.actionState(action.id);
    final canStart = state.canStartAction(action);
    final isRunning = state.isActionActive(action);
    final isStunned = state.isStunned;
    final canToggle = (canStart || isRunning) && !isStunned;

    return UnlockedActionCell(
      action: action,
      onTap: canToggle
          ? () => context.dispatch(ToggleActionAction(action: action))
          : null,
      child: Column(
        children: [
          const StunnedIndicator(),
          Text(action.name, style: labelStyle),
          Text('${action.minDuration.inSeconds} seconds'),
          const SizedBox(height: 4),
          XpBadgesRow(action: action),
          const SizedBox(height: 4),
          ActionProgressBar(action: action),
          MasteryProgressCell(masteryXp: actionState.masteryXp),
        ],
      ),
    );
  }
}

/// A wide red lozenge (diamond-shaped) badge showing the required level.
class LockedLevelBadge extends StatelessWidget {
  const LockedLevelBadge({required this.label, super.key});

  /// The level still needed, from [levelRequirementText].
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFE56767),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class RockTypeBadge extends StatelessWidget {
  const RockTypeBadge({required this.rockType, super.key});

  final RockType rockType;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (rockType) {
      RockType.essence => ('Essence', Style.rockTypeEssenceColor),
      RockType.ore => ('Ore', Style.rockTypeOreColor),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(label, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}
