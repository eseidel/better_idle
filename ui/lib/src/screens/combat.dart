import 'package:collection/collection.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/attack_style_selector.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/combat_effects.dart';
import 'package:ui/src/widgets/combat_event.dart';
import 'package:ui/src/widgets/compact_food_selector.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/currency_display.dart';
import 'package:ui/src/widgets/equipment_set_selector.dart';
import 'package:ui/src/widgets/flourishes.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/gameplay_settings.dart';
import 'package:ui/src/widgets/hp_bar.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/level_cap_choice.dart';
import 'package:ui/src/widgets/monster_drops_dialog.dart';
import 'package:ui/src/widgets/prayer_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/resume_button.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skills.dart';
import 'package:ui/src/widgets/spell_selector.dart';
import 'package:ui/src/widgets/style.dart';

class CombatPage extends StatelessWidget {
  const CombatPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;

    // Get the currently active combat action (if any)
    final activeActionId = state.currentActionId;
    CombatAction? activeMonster;
    CombatProgressState? combatState;
    if (activeActionId != null) {
      final action = state.registries.actionById(activeActionId);
      if (action is CombatAction) {
        activeMonster = action;
        combatState = state.combatProgress;
      }
    }

    // A combat event locks every fight outside its own areas.
    final combatLocked = state.isCombatLockedByEvent;
    // The dungeon or stronghold the player was last in, to enter again.
    final lastRun = switch (ResumeTarget.of(
      state.registries,
      state.lastActivity,
    )) {
      final target? when target.run != null => target,
      _ => null,
    };

    return GameScaffold(
      title: const Text('Combat'),
      actions: const [
        GameplaySettingsButton(
          settings: [
            GameplaySetting.autoSlayer,
            GameplaySetting.autoSwapFood,
            GameplaySetting.autoRestartDungeon,
          ],
        ),
      ],
      // Gear and food without a trip to the bank, as every skill page has.
      floatingActionButton: const SkillFab(skill: Skill.combat),
      body: RememberedScroll(
        preferenceKey: 'combatScroll',
        builder: (context, controller) => SingleChildScrollView(
          controller: controller,
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              PermadeathBanner(mode: state.gameMode),
              // Picks a dungeon just earned, one tap from where it was won.
              if (state.nextLevelCapChoice != null)
                const SizedBox(
                  width: double.infinity,
                  child: LevelCapChoiceCard(),
                ),
              // Select Combat Area, Dungeon, and Slayer Task buttons
              SizedBox(
                width: double.infinity,
                child: Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: combatLocked
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) =>
                                    const CombatAreaSelectionDialog(),
                              ),
                        icon: const CachedImage(
                          assetPath: 'assets/media/skills/combat/combat.png',
                          size: 20,
                        ),
                        label: const Text('Combat Area'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: combatLocked
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) => const DungeonSelectionDialog(),
                              ),
                        icon: const CachedImage(
                          assetPath: 'assets/media/skills/combat/dungeon.png',
                          size: 20,
                        ),
                        label: const Text('Dungeon'),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: double.infinity,
                child: Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: combatLocked
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) =>
                                    const StrongholdSelectionDialog(),
                              ),
                        icon: const CachedImage(
                          assetPath:
                              'assets/media/skills/combat/strongholds.png',
                          size: 20,
                        ),
                        label: const Text('Stronghold'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: combatLocked
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) =>
                                    const SlayerAreaSelectionDialog(),
                              ),
                        icon: const CachedImage(
                          assetPath: 'assets/media/skills/slayer/slayer.png',
                          size: 20,
                        ),
                        label: const Text('Slayer Area'),
                      ),
                    ),
                  ],
                ),
              ),
              if (activeMonster == null)
                const SizedBox(
                  width: double.infinity,
                  child: _FightAgainButton(),
                ),
              if (activeMonster == null && lastRun != null)
                SizedBox(
                  width: double.infinity,
                  child: _EnterAgainButton(target: lastRun),
                ),
              if (state.combatEvent case final eventState?)
                SizedBox(
                  width: _cardMaxWidth,
                  child: CombatEventCard(eventState: eventState),
                ),
              const SizedBox(width: _cardMaxWidth, child: _SlayerTaskCard()),

              // Player stats card with food
              SizedBox(
                width: _cardMaxWidth,
                child: _PlayerStatsCard(
                  playerHp: state.playerHp,
                  maxPlayerHp: state.maxPlayerHp,
                  equipment: state.equipment,
                  animateAttack: state.isPlayerActive,
                  attackTicksRemaining: combatState?.playerAttackTicksRemaining,
                  familiarAttack: state.hasAttackingFamiliar
                      ? (
                          ticksRemaining:
                              combatState?.summonAttackTicksRemaining,
                          totalTicks: state.familiarAttackTicks(
                            state.createCombatModifierProvider(
                              // UI display only.
                              conditionContext: ConditionContext.empty,
                            ),
                          ),
                        )
                      : null,
                  totalAttackTicks: activeMonster != null
                      ? attackIntervalTicks(
                          computePlayerStats(
                            state,
                            // UI display only, no live combat state.
                            conditionContext: ConditionContext.empty,
                          ).attackSpeed,
                        )
                      : null,
                  showAutoEat: state.hasAutoEat,
                  autoEatThresholdPercent: state
                      .createCombatModifierProvider(
                        conditionContext: ConditionContext.empty,
                      )
                      .autoEatThreshold,
                  effects: combatState?.effects.player ?? CombatantEffects.none,
                  specialAttack: combatState?.attacks.player,
                ),
              ),

              // Attack style selector
              const SizedBox(
                width: _cardMaxWidth,
                child: AttackStyleSelector(),
              ),

              // Spells: attacking with magic, or gear that lets other styles
              // use auras and curses.
              if (state.attackStyle.combatType == CombatType.magic ||
                  state.canAura ||
                  state.canCurse)
                const SizedBox(width: _cardMaxWidth, child: SpellSelector()),
              // Prayer toggles
              const SizedBox(width: _cardMaxWidth, child: PrayerSelector()),

              // Player combat stats card
              SizedBox(
                width: _cardMaxWidth,
                child: _PlayerCombatStatsCard(activeMonster: activeMonster),
              ),

              // Active combat section
              if (activeMonster != null) ...[
                // Sequence (dungeon/stronghold) progress indicator
                if (state.activeActivity case CombatActivity(
                  :final context,
                ) when context is SequenceCombatContext)
                  SizedBox(
                    width: _cardMaxWidth,
                    child: _SequenceProgressCard(
                      name: switch (context.sequenceType) {
                        SequenceType.dungeon =>
                          state.registries.combat.dungeons
                              .byId(context.sequenceId)
                              .name,
                        SequenceType.stronghold =>
                          state.registries.combat.strongholds
                              .byId(context.sequenceId)
                              .nameAt(context.strongholdTier),
                        SequenceType.event =>
                          state.registries.slayer.areas
                                  .byId(context.sequenceId)
                                  ?.name ??
                              context.sequenceId.name,
                      },
                      assetPath: switch (context.sequenceType) {
                        SequenceType.dungeon =>
                          'assets/media/skills/combat/dungeon.png',
                        SequenceType.stronghold =>
                          'assets/media/skills/combat/strongholds.png',
                        SequenceType.event =>
                          'assets/media/skills/combat/impending_darkness.png',
                      },
                      currentMonsterIndex: context.currentMonsterIndex,
                      totalMonsters: context.monsterIds.length,
                    ),
                  ),
                SizedBox(
                  width: _cardMaxWidth,
                  child: _MonsterCard(
                    action: activeMonster,
                    combatState: combatState,
                    isInCombat: true,
                  ),
                ),
                if (combatState?.paused ?? false)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => context.dispatch(ResumeDungeonAction()),
                      child: Text('Fight ${activeMonster.name}'),
                    ),
                  ),
                if (state.isStunned)
                  const SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: null,
                      child: Text('Stunned'),
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => context.dispatch(StopCombatAction()),
                      child: const Text('Run Away'),
                    ),
                  ),
              ],

              // Loot container (shown when there's loot)
              if (state.hasLoot)
                SizedBox(
                  width: _cardMaxWidth,
                  child: _LootContainerCard(loot: state.loot),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Maximum width for combat cards so they flow into multiple columns on wide
/// screens. On narrower screens, the Wrap constrains children to the available
/// width, so cards will shrink below this on mobile.
const double _cardMaxWidth = 500;

class _LootContainerCard extends StatelessWidget {
  const _LootContainerCard({required this.loot});

  final LootState loot;

  void _collectAll(BuildContext context) {
    context.dispatch(CollectAllLootAction());
    // What the bank had no room for stays.
    final left = context.read().loot.stacks.toSet();
    FlightLayer.maybeOf(context)?.flyToBank([
      for (final stack in loot.stacks)
        if (!left.contains(stack)) (stack, stack.item),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.inventory_2, size: 20),
                const SizedBox(width: 8),
                Text(
                  'Loot (${loot.stackCount}/$maxLootStacks)',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                ElevatedButton.icon(
                  onPressed: () => _collectAll(context),
                  icon: const Icon(Icons.download, size: 18),
                  label: const Text('Loot All'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Display loot items in a wrap
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final stack in loot.stacks)
                  FlightAnchor(
                    tag: stack,
                    child: _LootItemTile(stack: stack),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LootItemTile extends StatelessWidget {
  const _LootItemTile({required this.stack});

  final ItemStack stack;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 60,
      height: 70,
      decoration: BoxDecoration(
        color: Style.containerBackgroundFilled,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Style.iconColorDefault),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ItemImage(item: stack.item),
          const SizedBox(height: 2),
          Text(
            '${stack.count}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// The monster the player last started a fight with, if it still exists.
CombatAction? lastFoughtMonster(GlobalState state) {
  final id = _lastMonsterId(state);
  if (id == null) return null;
  return state.registries.combat.monsters.firstWhereOrNull(
    (m) => m.id.localId == id,
  );
}

MelvorId? _lastMonsterId(GlobalState state) =>
    state.selectedSkillAction(lastMonsterSkill);

/// One tap to fight the last monster again, instead of reopening its area.
class _FightAgainButton extends StatelessWidget {
  const _FightAgainButton();

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final monster = lastFoughtMonster(state);
    if (monster == null) return const SizedBox.shrink();
    final area = state.registries.monsterArea(monster.id.localId);
    final canEnter = area == null || state.unmetEntryRequirements(area).isEmpty;
    return ElevatedButton.icon(
      onPressed: state.isStunned || state.isCombatLockedByEvent || !canEnter
          ? null
          : () => context.dispatch(StartCombatAction(combatAction: monster)),
      icon: CachedImage(assetPath: monster.media, size: 24),
      label: Text('Fight ${monster.name}'),
    );
  }
}

/// One tap to enter the dungeon or stronghold the player was last in,
/// instead of four (Dungeon, its tab, the dungeon, Start).
class _EnterAgainButton extends StatelessWidget {
  const _EnterAgainButton({required this.target});

  final ResumeTarget target;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final run = target.run!;
    final canEnter = state.unmetEntryRequirements(run).isEmpty;
    return ElevatedButton.icon(
      onPressed: state.isStunned || state.isCombatLockedByEvent || !canEnter
          ? null
          : () => context.dispatch(target.start()),
      icon: CachedImage(assetPath: run.media, size: 24),
      label: Text('Enter ${run.name} again'),
    );
  }
}

class CombatAreaSelectionDialog extends StatelessWidget {
  const CombatAreaSelectionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final areas = state.zonesInOpenRealms(state.registries.combatAreas.all);

    // Get the currently active combat action (if any)
    final activeActionId = state.currentActionId;
    CombatAction? activeMonster;
    if (activeActionId != null) {
      final action = state.registries.actionById(activeActionId);
      if (action is CombatAction) {
        activeMonster = action;
      }
    }

    return AlertDialog(
      title: const Text('Select Combat Area'),
      content: SizedBox(
        width: double.maxFinite,
        child: RememberedScroll(
          preferenceKey: 'combatAreaPickerScroll',
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final area in areas)
                  _CombatAreaTile(
                    area: area,
                    activeMonster: activeMonster,
                    isStunned: state.isStunned,
                  ),
              ],
            ),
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

class DungeonSelectionDialog extends StatelessWidget {
  const DungeonSelectionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final dungeons = state.zonesInOpenRealms(state.registries.dungeons.all);

    // Check if currently in a dungeon
    final activeDungeonId = switch (state.activeActivity) {
      CombatActivity(:final SequenceCombatContext context) =>
        context.sequenceId,
      _ => null,
    };

    return _SequenceSelectionDialog(
      title: 'Select Dungeon',
      entries: [
        for (final dungeon in dungeons)
          _SequenceEntry(
            id: dungeon.id,
            name: dungeon.name,
            monsterIds: dungeon.monsterIds,
            media: dungeon.media,
            isActive: activeDungeonId == dungeon.id,
            completionCount: state.dungeonCompletions[dungeon.id] ?? 0,
            unmet: state.unmetEntryRequirements(dungeon),
            contents: switch (dungeon.eventId) {
              final eventId? =>
                'An event of '
                    '${state.registries.combat.eventById(eventId).stageCount} '
                    'stages',
              null => null,
            },
            onEnter: () =>
                context.dispatch(StartDungeonAction(dungeon: dungeon)),
            confirm: dungeon.eventId == null
                ? null
                : (context) async =>
                      await showDialog<bool>(
                        context: context,
                        builder: (_) =>
                            StartCombatEventDialog(dungeon: dungeon),
                      ) ??
                      false,
          ),
      ],
      isStunned: state.isStunned,
    );
  }
}

class StrongholdSelectionDialog extends StatelessWidget {
  const StrongholdSelectionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final strongholds = state.zonesInOpenRealms(
      state.registries.strongholds.all,
    );

    SequenceCombatContext? activeRun;
    if (state.activeActivity case CombatActivity(:final context)
        when context is SequenceCombatContext &&
            context.sequenceType == SequenceType.stronghold) {
      activeRun = context;
    }

    return AlertDialog(
      title: const Text('Select Stronghold'),
      content: SizedBox(
        width: double.maxFinite,
        child: RememberedScroll(
          preferenceKey: 'combatStrongholdPickerScroll',
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final stronghold in strongholds)
                  _StrongholdTile(
                    stronghold: stronghold,
                    activeTier: activeRun?.sequenceId == stronghold.id
                        ? activeRun!.strongholdTier
                        : null,
                  ),
              ],
            ),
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

/// A stronghold with a row per tier, so any tier starts in one tap.
class _StrongholdTile extends StatelessWidget {
  const _StrongholdTile({required this.stronghold, this.activeTier});

  final Stronghold stronghold;

  /// The tier being fought here now, if any.
  final StrongholdTier? activeTier;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final unmet = state.unmetEntryRequirements(stronghold);
    return Card(
      color: activeTier != null ? Style.activeColorLight : null,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: CachedImage(assetPath: stronghold.media, size: 40),
              title: Text(stronghold.name),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${stronghold.monsterIds.length} monsters • Completed: '
                    '${state.strongholdCompletions[stronghold.id] ?? 0}',
                  ),
                  if (unmet.isNotEmpty)
                    UnmetRequirements(
                      requirements: unmet,
                      registries: state.registries,
                    ),
                ],
              ),
            ),
            for (final tier in stronghold.tiers.keys)
              _StrongholdTierRow(
                stronghold: stronghold,
                tier: tier,
                isActive: tier == activeTier,
                isLocked: unmet.isNotEmpty,
              ),
          ],
        ),
      ),
    );
  }
}

class _StrongholdTierRow extends StatelessWidget {
  const _StrongholdTierRow({
    required this.stronghold,
    required this.tier,
    required this.isActive,
    required this.isLocked,
  });

  final Stronghold stronghold;
  final StrongholdTier tier;
  final bool isActive;

  /// Whether the stronghold's entry requirements are unmet.
  final bool isLocked;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final info = stronghold.tier(tier);
    final items = state.registries.items;
    final missing = state.missingStrongholdTierItems(stronghold, tier);
    final rewards = [
      for (final reward in info.rewardItems)
        '${reward.quantity}x ${items.byId(reward.itemId).name}',
    ].join(', ');
    final chance = info.rewardChance >= 100
        ? ''
        : ' (${formatChance(info.rewardChance)} chance)';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tier.jsonName,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (rewards.isNotEmpty)
                  Text(
                    'Reward: $rewards$chance',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Style.textColorSecondary,
                    ),
                  ),
                if (missing.isNotEmpty)
                  Text(
                    'Equip: ${missing.map((item) => item.name).join(', ')}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Style.textColorWarning,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isActive)
            const Icon(Icons.flash_on, color: Style.activeColor)
          else
            ElevatedButton(
              key: ValueKey('enter-${stronghold.id.localId}-${tier.name}'),
              onPressed: state.isStunned || isLocked || missing.isNotEmpty
                  ? null
                  : () {
                      context.dispatch(
                        StartStrongholdAction(
                          stronghold: stronghold,
                          tier: tier,
                        ),
                      );
                      Navigator.of(context).pop();
                    },
              child: const Text('Enter'),
            ),
        ],
      ),
    );
  }
}

@immutable
class _SequenceEntry {
  const _SequenceEntry({
    required this.id,
    required this.name,
    required this.monsterIds,
    required this.isActive,
    required this.completionCount,
    required this.onEnter,
    this.unmet = const [],
    this.media,
    this.confirm,
    this.contents,
  });

  final MelvorId id;
  final String name;
  final List<MelvorId> monsterIds;
  final String? media;
  final bool isActive;
  final int completionCount;
  final VoidCallback onEnter;

  /// Asks before entering; [onEnter] runs only if it answers true.
  final Future<bool> Function(BuildContext context)? confirm;

  /// Entry requirements still to meet; Enter stays disabled until empty.
  final List<ShopRequirement> unmet;

  /// What a run holds, in place of its monster count (an event dungeon
  /// lists no monsters: it starts the event).
  final String? contents;
}

class _SequenceSelectionDialog extends StatelessWidget {
  const _SequenceSelectionDialog({
    required this.title,
    required this.entries,
    required this.isStunned,
  });

  final String title;
  final List<_SequenceEntry> entries;
  final bool isStunned;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: double.maxFinite,
        child: RememberedScroll(
          preferenceKey: 'combatSequencePickerScroll.$title',
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in entries)
                  _SequenceTile(entry: entry, isStunned: isStunned),
              ],
            ),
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

class _SequenceTile extends StatelessWidget {
  const _SequenceTile({required this.entry, required this.isStunned});

  final _SequenceEntry entry;
  final bool isStunned;

  @override
  Widget build(BuildContext context) {
    final contents = entry.contents ?? '${entry.monsterIds.length} monsters';

    return Card(
      color: entry.isActive ? Style.activeColorLight : null,
      child: ListTile(
        leading: CachedImage(assetPath: entry.media, size: 40),
        title: Text(entry.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$contents • Completed: ${entry.completionCount}'),
            if (entry.unmet.isNotEmpty)
              UnmetRequirements(
                requirements: entry.unmet,
                registries: context.state.registries,
              ),
          ],
        ),
        trailing: entry.isActive
            ? const Icon(Icons.flash_on, color: Style.activeColor)
            : ElevatedButton(
                key: ValueKey('enter-${entry.id.localId}'),
                onPressed: isStunned || entry.unmet.isNotEmpty
                    ? null
                    : () async {
                        final confirm = entry.confirm;
                        if (confirm != null && !await confirm(context)) return;
                        if (!context.mounted) return;
                        entry.onEnter();
                        Navigator.of(context).pop();
                      },
                child: const Text('Enter'),
              ),
      ),
    );
  }
}

class _SequenceProgressCard extends StatelessWidget {
  const _SequenceProgressCard({
    required this.name,
    required this.assetPath,
    required this.currentMonsterIndex,
    required this.totalMonsters,
  });

  final String name;
  final String assetPath;
  final int currentMonsterIndex;
  final int totalMonsters;

  @override
  Widget build(BuildContext context) {
    final progress = (currentMonsterIndex + 1) / totalMonsters;

    return Card(
      color: Style.activeColorLight,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CachedImage(assetPath: assetPath, size: 20),
                const SizedBox(width: 8),
                Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: progress,
              backgroundColor: Colors.grey[300],
              valueColor: const AlwaysStoppedAnimation<Color>(
                Style.activeColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Monster ${currentMonsterIndex + 1} of $totalMonsters',
              style: const TextStyle(
                color: Style.textColorSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CombatAreaTile extends StatelessWidget {
  const _CombatAreaTile({
    required this.area,
    required this.activeMonster,
    required this.isStunned,
  });

  final CombatArea area;
  final CombatAction? activeMonster;
  final bool isStunned;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    // Resolve monster IDs to actual CombatAction objects
    final combat = state.registries.combat;
    final monsters = area.monsterIds.map(combat.monsterById).toList();
    final unmet = state.unmetEntryRequirements(area);

    // Check if any monster in this area is being fought
    final activeId = activeMonster?.id;
    final hasActiveMonster =
        activeId != null && area.monsterIds.contains(activeId.localId);

    return Card(
      color: hasActiveMonster ? Style.activeColorLight : null,
      child: ExpansionTile(
        leading: area.media != null
            ? CachedImage(assetPath: area.media, size: 40)
            : null,
        title: Text(area.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${monsters.length} monsters'),
            if (unmet.isNotEmpty)
              UnmetRequirements(
                requirements: unmet,
                registries: state.registries,
              ),
          ],
        ),
        initiallyExpanded:
            hasActiveMonster || area.monsterIds.contains(_lastMonsterId(state)),
        children: monsters
            .map(
              (monster) => _MonsterListTile(
                monster: monster,
                isActive: activeMonster?.id == monster.id,
                isStunned: isStunned || unmet.isNotEmpty,
              ),
            )
            .toList(),
      ),
    );
  }
}

class _MonsterListTile extends StatelessWidget {
  const _MonsterListTile({
    required this.monster,
    required this.isActive,
    required this.isStunned,
    this.onFight,
  });

  final CombatAction monster;
  final bool isActive;
  final bool isStunned;

  /// Custom fight callback. If null, dispatches [StartCombatAction].
  final VoidCallback? onFight;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: isActive ? Style.activeColorLight : null,
      child: ListTile(
        leading: monster.media != null
            ? CachedImage(assetPath: monster.media, size: 40)
            : null,
        title: Row(
          children: [
            CachedImage(assetPath: monster.attackType.assetPath, size: 16),
            const SizedBox(width: 4),
            Text(monster.name),
          ],
        ),
        subtitle: Row(
          children: [
            Text('Lvl ${monster.combatLevel} • '),
            const SkillImage(skill: Skill.hitpoints, size: 14),
            Text(' ${context.state.enemyMaxHitpoints(monster)}'),
          ],
        ),
        trailing: isActive
            ? const Icon(Icons.flash_on, color: Style.activeColor)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => MonsterDropsDialog(monster: monster),
                    ),
                    child: const Text('Drops'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: isStunned
                        ? null
                        : onFight ??
                              () {
                                context.dispatch(
                                  StartCombatAction(combatAction: monster),
                                );
                                Navigator.of(context).pop();
                              },
                    child: const Text('Fight'),
                  ),
                ],
              ),
      ),
    );
  }
}

class _PlayerStatsCard extends StatelessWidget {
  const _PlayerStatsCard({
    required this.playerHp,
    required this.maxPlayerHp,
    required this.equipment,
    required this.animateAttack,
    this.attackTicksRemaining,
    this.totalAttackTicks,
    this.familiarAttack,
    this.showAutoEat = false,
    this.autoEatThresholdPercent = 0,
    this.effects = CombatantEffects.none,
    this.specialAttack,
  });

  final int playerHp;
  final int maxPlayerHp;
  final Equipment equipment;
  final int? attackTicksRemaining;
  final int? totalAttackTicks;

  /// The familiar's attack timer, when a familiar attacks.
  final ({int? ticksRemaining, int totalTicks})? familiarAttack;
  final bool animateAttack;
  final bool showAutoEat;
  final int autoEatThresholdPercent;

  /// Combat effects on the player.
  final CombatantEffects effects;

  /// The player's special attack under way or used last.
  final SpecialAttackProgress? specialAttack;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Player',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            PlayerHpDisplay(
              currentHp: playerHp,
              maxHp: maxPlayerHp,
              showAutoEat: showAutoEat,
              autoEatThresholdPercent: autoEatThresholdPercent,
            ),
            ActiveEffectsRow(
              effects: effects,
              registry: context.state.registries.combatEffects,
            ),
            const SizedBox(height: 8),
            AttackBar(
              ticksRemaining: attackTicksRemaining,
              totalTicks: totalAttackTicks,
              animate: animateAttack,
            ),
            SpecialAttackLabel(
              progress: specialAttack,
              registry: context.state.registries.combatEffects,
            ),
            if (familiarAttack case final familiar?) ...[
              const SizedBox(height: 8),
              const Text('Familiar', style: TextStyle(fontSize: 12)),
              AttackBar(
                ticksRemaining: familiar.ticksRemaining,
                totalTicks: familiar.totalTicks,
                animate: animateAttack,
                height: 6,
              ),
            ],
            const SizedBox(height: 12),
            const EquipmentSetSelector(),
            // Compact food selector
            CompactFoodSelector(equipment: equipment),
          ],
        ),
      ),
    );
  }
}

class _PlayerCombatStatsCard extends StatelessWidget {
  const _PlayerCombatStatsCard({this.activeMonster});

  final CombatAction? activeMonster;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    // TODO(eseidel): Pass real ConditionContext from combat state.
    final playerStats = computePlayerStats(
      state,
      conditionContext: ConditionContext.empty, // UI display only.
    );
    final attackStyle = state.attackStyle;
    final combatType = attackStyle.combatType;

    // Get modifiers for crit and lifesteal
    final modifiers = state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty, // UI display only.
    );

    // Calculate crit chance based on combat type
    final critChance = switch (combatType) {
      CombatType.melee => modifiers.meleeCritChance,
      CombatType.ranged => modifiers.rangedCritChance,
      CombatType.magic => modifiers.magicCritChance,
    };

    // Calculate lifesteal based on combat type
    final lifesteal =
        modifiers.lifesteal +
        switch (combatType) {
          CombatType.melee => modifiers.meleeLifesteal,
          CombatType.ranged => modifiers.rangedLifesteal,
          CombatType.magic => modifiers.magicLifesteal,
        };

    // Calculate hit chance if there's an active monster
    double? hitChance;
    if (activeMonster != null) {
      final monsterStats = MonsterCombatStats.withEffects(
        activeMonster!,
        EffectContributions.none,
        numberMultiplier: state.numberMultiplier,
        areaPassives: state.enemyAreaPassives(activeMonster!),
        fromPlayer: state.enemyModifiers(ConditionContext.empty),
      );
      // Player attacks against the monster's evasion for player's combat type
      final monsterEvasion = switch (combatType) {
        CombatType.melee => monsterStats.meleeEvasion,
        CombatType.ranged => monsterStats.rangedEvasion,
        CombatType.magic => monsterStats.magicEvasion,
      };
      hitChance = CombatCalculator.calculateHitChance(
        playerStats.accuracy,
        monsterEvasion,
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Combat Stats',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            _StatRow(
              icon: CachedImage(assetPath: combatType.assetPath, size: 16),
              label: 'Damage Type',
              value:
                  combatType.name[0].toUpperCase() +
                  combatType.name.substring(1),
            ),
            _StatRow(label: 'Minimum Hit', value: '${playerStats.minHit}'),
            _StatRow(label: 'Maximum Hit', value: '${playerStats.maxHit}'),
            _StatRow(
              label: 'Chance to Hit',
              value: hitChance != null
                  ? '${(hitChance * 100).toStringAsFixed(1)}%'
                  : '-',
            ),
            _StatRow(
              label: 'Accuracy Rating',
              value: '${playerStats.accuracy}',
            ),
            if (state.hasAttackingFamiliar)
              _StatRow(
                label: 'Familiar Max Hit',
                value: '${state.familiarMaxHit(modifiers)}',
              ),
            _StatRow(label: 'Crit Chance', value: '$critChance%'),
            const _StatRow(label: 'Crit Multiplier', value: '150%'),
            _StatRow(label: 'Lifesteal', value: '$lifesteal%'),
            _StatRow(
              label: 'Damage Reduction',
              value:
                  '${(playerStats.damageReduction * 100).toStringAsFixed(1)}%',
            ),
            const Divider(),
            _StatRow(
              icon: const CachedImage(
                assetPath: 'assets/media/skills/combat/attack.png',
                size: 16,
              ),
              label: 'Melee Evasion',
              value: '${playerStats.meleeEvasion}',
            ),
            _StatRow(
              icon: const CachedImage(
                assetPath: 'assets/media/skills/ranged/ranged.png',
                size: 16,
              ),
              label: 'Ranged Evasion',
              value: '${playerStats.rangedEvasion}',
            ),
            _StatRow(
              icon: const CachedImage(
                assetPath: 'assets/media/skills/magic/magic.png',
                size: 16,
              ),
              label: 'Magic Evasion',
              value: '${playerStats.magicEvasion}',
            ),
            _StatRow(
              icon: const SkillImage(skill: Skill.prayer, size: 16),
              label: 'Prayer Points',
              value: '${state.prayerPoints}',
            ),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value, this.icon});

  final Widget? icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          if (icon != null) ...[icon!, const SizedBox(width: 6)],
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Style.textColorSecondary),
            ),
          ),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _MonsterCard extends StatelessWidget {
  const _MonsterCard({
    required this.action,
    required this.combatState,
    required this.isInCombat,
  });

  final CombatAction action;
  final CombatProgressState? combatState;
  final bool isInCombat;

  static String _formatPercent(double value) =>
      '${(value * 100).toStringAsFixed(1)}%';

  @override
  Widget build(BuildContext context) {
    final isSpawning = combatState?.isSpawning ?? false;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: isSpawning ? _buildSpawning() : _buildActive(context),
      ),
    );
  }

  Widget _buildSpawning() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              action.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 8),
            Text(
              'Lvl ${action.combatLevel}',
              style: TextStyle(color: Style.levelTextColor),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Center(
            child: Column(
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 8),
                Text(
                  'Monster spawning...',
                  style: TextStyle(
                    fontStyle: FontStyle.italic,
                    color: Style.textColorSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActive(BuildContext context) {
    final state = context.state;
    final maxHp = state.enemyMaxHitpoints(action);
    final currentHp = combatState?.monsterHp ?? maxHp;
    final maxBarrier = state.enemyMaxBarrier(action);
    final currentBarrier = combatState?.monsterBarrier ?? maxBarrier;
    final effects = combatState?.effects.monster ?? CombatantEffects.none;
    final effectRegistry = state.registries.combatEffects;
    final rolled = combatState?.rolledAttackType;
    final monsterStats = MonsterCombatStats.withEffects(
      action,
      EffectContributions.of(effects, effectRegistry),
      numberMultiplier: state.numberMultiplier,
      areaPassives: state.enemyAreaPassives(action),
      // UI display only.
      fromPlayer: state.enemyModifiers(ConditionContext.empty),
      rolled: rolled,
    );
    final playerStats = computePlayerStats(
      state,
      conditionContext: ConditionContext.empty, // UI display only.
    );

    // Calculate monster's hit chance against player
    final monsterHitChance = CombatCalculator.monsterHitChance(
      monsterStats,
      playerStats,
      action.attackTypeFor(rolled),
    );

    final attackType = action.attackTypeFor(rolled);
    final attackTypeName =
        attackType.name[0].toUpperCase() + attackType.name.substring(1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: action.media != null
              ? CachedImage(assetPath: action.media, size: 80)
              : const Icon(Icons.bug_report, size: 80),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              action.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 8),
            Text(
              'Lvl ${action.combatLevel}',
              style: TextStyle(color: Style.levelTextColor),
            ),
          ],
        ),
        MonsterPassivesRow(passives: action.passives),
        MonsterSpecialAttacksRow(attacks: action.attacks),
        const SizedBox(height: 8),
        // Atlas of Discovery monsters spawn with a barrier that must
        // break before their hit points take damage.
        if (maxBarrier > 0) ...[
          HpBar(
            currentHp: currentBarrier,
            maxHp: maxBarrier,
            color: Style.monsterBarrierBarColor,
          ),
          Text('Barrier: $currentBarrier / $maxBarrier'),
          const SizedBox(height: 4),
        ],
        HpBar(
          currentHp: currentHp,
          maxHp: maxHp,
          color: Style.monsterHpBarColor,
        ),
        Text('HP: $currentHp / $maxHp'),
        ActiveEffectsRow(effects: effects, registry: effectRegistry),
        const SizedBox(height: 8),
        AttackBar(
          ticksRemaining: combatState?.monsterAttackTicksRemaining,
          totalTicks: isInCombat
              ? ticksFromDuration(
                  Duration(milliseconds: (action.attackSpeed * 1000).round()),
                )
              : null,
          animate: state.isMonsterActive,
        ),
        SpecialAttackLabel(
          progress: combatState?.attacks.monster,
          registry: effectRegistry,
        ),
        const SizedBox(height: 12),
        // Offensive Stats
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: Style.iconColorDefault),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Offensive Stats',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              _StatRow(
                icon: CachedImage(assetPath: attackType.assetPath, size: 16),
                label: 'Damage Type',
                value: attackTypeName,
              ),
              _StatRow(label: 'Minimum Hit', value: '${monsterStats.minHit}'),
              _StatRow(label: 'Maximum Hit', value: '${monsterStats.maxHit}'),
              _StatRow(
                label: 'Chance to Hit',
                value: '${(monsterHitChance * 100).toStringAsFixed(1)}%',
              ),
              _StatRow(
                label: 'Accuracy Rating',
                value: '${monsterStats.accuracy}',
              ),
              _StatRow(label: 'Attack Speed', value: '${action.attackSpeed}s'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Defensive Stats
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: Style.iconColorDefault),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Defensive Stats',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              _StatRow(
                icon: const CachedImage(
                  assetPath: 'assets/media/skills/combat/attack.png',
                  size: 16,
                ),
                label: 'Melee Evasion',
                value: '${monsterStats.meleeEvasion}',
              ),
              _StatRow(
                icon: const CachedImage(
                  assetPath: 'assets/media/skills/ranged/ranged.png',
                  size: 16,
                ),
                label: 'Ranged Evasion',
                value: '${monsterStats.rangedEvasion}',
              ),
              _StatRow(
                icon: const CachedImage(
                  assetPath: 'assets/media/skills/magic/magic.png',
                  size: 16,
                ),
                label: 'Magic Evasion',
                value: '${monsterStats.magicEvasion}',
              ),
              _StatRow(
                icon: const Icon(Icons.shield, size: 16),
                label: 'Damage Reduction',
                value: _formatPercent(monsterStats.damageReduction),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'GP Drop: ${action.minGpDrop}-${action.maxGpDrop}',
          style: const TextStyle(color: Style.textColorSecondary),
        ),
        if (isInCombat)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Fighting...'),
              ],
            ),
          ),
      ],
    );
  }
}

class _SlayerTaskCard extends StatelessWidget {
  const _SlayerTaskCard();

  @override
  Widget build(BuildContext context) {
    final state = context.state;

    final task = state.slayerTask;
    final hasTask = task != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: always visible.
            Row(
              children: [
                const CachedImage(
                  assetPath: 'assets/media/skills/slayer/slayer.png',
                  size: 24,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Slayer Task',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                ElevatedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const SlayerTaskSelectionDialog(),
                  ),
                  child: const Text('New Task'),
                ),
              ],
            ),
            // Task details: only when a task is active.
            if (hasTask) ...[
              const Divider(),
              _SlayerTaskDetails(task: task),
              const SizedBox(height: 8),
              _SlayerTaskActions(task: task),
            ] else
              const _QuickRollButton(),
          ],
        ),
      ),
    );
  }
}

class _SlayerTaskDetails extends StatelessWidget {
  const _SlayerTaskDetails({required this.task});

  final SlayerTask task;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final combat = state.registries.combat;
    final category = state.registries.slayer.categoryById(task.categoryId);
    final monster = combat.monsterById(task.monsterId);

    final isFighting = state.isActionActive(monster);

    return Row(
      children: [
        CachedImage(assetPath: monster.media, size: 48),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                category.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                '${task.killsRemaining} x ${monster.name}',
                style: const TextStyle(color: Style.textColorSecondary),
              ),
            ],
          ),
        ),
        ElevatedButton(
          onPressed: isFighting
              ? null
              : () =>
                    context.dispatch(StartCombatAction(combatAction: monster)),
          child: const Text('Fight'),
        ),
      ],
    );
  }
}

/// UI preference key remembering the slayer category the player last rolled.
const lastSlayerCategoryKey = 'lastSlayerCategory';

/// The category to offer for a quick roll: the active task's category, else
/// the one the player last chose (if they can still roll it).
SlayerTaskCategory? _rememberedSlayerCategory(GlobalState state) {
  final slayer = state.registries.slayer.taskCategories;
  final task = state.slayerTask;
  if (task != null) return slayer.byId(task.categoryId);
  final saved = uiPreferences.getString(lastSlayerCategoryKey);
  if (saved == null) return null;
  for (final category in slayer.all) {
    if (category.id.toJson() == saved &&
        state.canRollSlayerCategory(category)) {
      return category;
    }
  }
  return null;
}

/// Rolls a task in [category] and, if [fight], starts fighting its monster.
void _rollSlayerTask(
  BuildContext context,
  SlayerTaskCategory category, {
  bool fight = false,
}) {
  uiPreferences.setString(lastSlayerCategoryKey, category.id.toJson());
  context.dispatch(StartSlayerTaskAction(category: category, fight: fight));
}

/// One-tap roll of the category the player used last, which also starts the
/// fight: repeating a task type is one tap instead of three (New Task, the
/// category, Fight).
class _QuickRollButton extends StatelessWidget {
  const _QuickRollButton();

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final category = _rememberedSlayerCategory(state);
    if (category == null) return const SizedBox.shrink();
    final cost = state.slayerRollCost(category);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: _CostButton(
        label: 'Roll ${category.name} & fight',
        cost: cost,
        state: state,
        onPressed: state.isStunned
            ? null
            : () => _rollSlayerTask(context, category, fight: true),
      ),
    );
  }
}

/// Extend and reroll for the active task. Rerolling while fighting the
/// task's monster moves the fight to the new one.
class _SlayerTaskActions extends StatelessWidget {
  const _SlayerTaskActions({required this.task});

  final SlayerTask task;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final category = state.registries.slayer.taskCategories.byId(
      task.categoryId,
    );
    final fightingTask =
        state.currentActionId == ActionId(Skill.combat.id, task.monsterId);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (task.extended)
          const Chip(label: Text('Extended'))
        else
          _CostButton(
            label: 'Extend',
            cost: state.slayerExtensionCost(category),
            state: state,
            onPressed: state.canExtendSlayerTask
                ? () => context.dispatch(ExtendSlayerTaskAction())
                : null,
          ),
        _CostButton(
          label: 'Reroll',
          cost: state.slayerRollCost(category),
          state: state,
          onPressed: state.isStunned
              ? null
              : () => _rollSlayerTask(context, category, fight: fightingTask),
        ),
      ],
    );
  }
}

/// An outlined button labelled with what it costs; the amount is colored
/// when the player cannot afford it.
class _CostButton extends StatelessWidget {
  const _CostButton({
    required this.label,
    required this.cost,
    required this.state,
    required this.onPressed,
  });

  final String label;
  final CurrencyCosts cost;
  final GlobalState state;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed != null && state.canAffordCosts(cost)
          ? onPressed
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          const SizedBox(width: 8),
          CurrencyListDisplay.fromCosts(
            cost,
            canAfford: {
              for (final c in cost.costs)
                c.currency: state.currency(c.currency) >= c.amount,
            },
            emptyText: 'Free',
          ),
        ],
      ),
    );
  }
}

class SlayerAreaSelectionDialog extends StatelessWidget {
  const SlayerAreaSelectionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final areas = state.zonesInOpenRealms(state.registries.slayer.areas.all);

    final activeActionId = state.currentActionId;
    CombatAction? activeMonster;
    if (activeActionId != null) {
      final action = state.registries.actionById(activeActionId);
      if (action is CombatAction) {
        activeMonster = action;
      }
    }

    return AlertDialog(
      title: const Text('Select Slayer Area'),
      content: SizedBox(
        width: double.maxFinite,
        child: RememberedScroll(
          preferenceKey: 'combatSlayerAreaPickerScroll',
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final area in areas)
                  _SlayerAreaTile(
                    area: area,
                    activeMonster: activeMonster,
                    isStunned: state.isStunned,
                  ),
              ],
            ),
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

class _SlayerAreaTile extends StatelessWidget {
  const _SlayerAreaTile({
    required this.area,
    required this.activeMonster,
    required this.isStunned,
  });

  final SlayerArea area;
  final CombatAction? activeMonster;
  final bool isStunned;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final combat = state.registries.combat;
    final monsters = area.monsterIds.map(combat.monsterById).toList();
    final unmet = state.unmetEntryRequirements(area);
    final meetsRequirements = unmet.isEmpty;

    final activeId = activeMonster?.id;
    final hasActiveMonster =
        activeId != null && area.monsterIds.contains(activeId.localId);

    return Card(
      color: hasActiveMonster ? Style.activeColorLight : null,
      child: ExpansionTile(
        leading: CachedImage(assetPath: area.media, size: 40),
        title: Text(area.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${monsters.length} monsters'),
            if (!meetsRequirements)
              UnmetRequirements(
                requirements: unmet,
                registries: state.registries,
              ),
            if (area.areaEffectDescription != null)
              Text(
                area.areaEffectDescription!,
                style: const TextStyle(
                  fontSize: 12,
                  color: Style.textColorSecondary,
                ),
              ),
          ],
        ),
        initiallyExpanded:
            hasActiveMonster || area.monsterIds.contains(_lastMonsterId(state)),
        children: monsters
            .map(
              (monster) => _MonsterListTile(
                monster: monster,
                isActive: activeMonster?.id == monster.id,
                isStunned: isStunned || !meetsRequirements,
                onFight: meetsRequirements
                    ? () {
                        context.dispatch(
                          StartSlayerAreaCombatAction(
                            area: area,
                            monster: monster,
                          ),
                        );
                        Navigator.of(context).pop();
                      }
                    : null,
              ),
            )
            .toList(),
      ),
    );
  }
}

class SlayerTaskSelectionDialog extends StatelessWidget {
  const SlayerTaskSelectionDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    // Melvor shows one realm's categories at a time; every open realm's
    // are listed here, so no realm needs picking first.
    final categories = state.registries.slayer.taskCategories.all.where(
      (category) => state.isRealmUnlocked(category.realm),
    );

    return AlertDialog(
      title: const Text('Select Slayer Task'),
      content: SizedBox(
        width: double.maxFinite,
        child: RememberedScroll(
          preferenceKey: 'combatSlayerTaskPickerScroll',
          builder: (context, controller) => SingleChildScrollView(
            controller: controller,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final category in categories)
                  _SlayerTaskCategoryTile(
                    category: category,
                    isStunned: state.isStunned,
                  ),
              ],
            ),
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

class _SlayerTaskCategoryTile extends StatelessWidget {
  const _SlayerTaskCategoryTile({
    required this.category,
    required this.isStunned,
  });

  final SlayerTaskCategory category;
  final bool isStunned;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isUnlocked = state.canRollSlayerCategory(category);

    // Check affordability per currency for color-coding.
    final rollCost = state.slayerRollCost(category);
    final canAffordMap = <Currency, bool>{};
    var canAfford = true;
    for (final cost in rollCost.costs) {
      final affordable = state.currency(cost.currency) >= cost.amount;
      canAffordMap[cost.currency] = affordable;
      if (!affordable) canAfford = false;
    }

    final canStart = isUnlocked && canAfford && !isStunned;

    // Combat level range from monster selection.
    final levelRange = switch (category.monsterSelection) {
      CombatLevelSelection(:final minLevel, maxLevel: null) => '$minLevel+',
      CombatLevelSelection(:final minLevel, :final maxLevel) =>
        '$minLevel - $maxLevel',
      AbyssSelection(:final areaId) => areaId.name,
    };

    return Card(
      child: InkWell(
        onTap: canStart
            ? () {
                _rollSlayerTask(context, category);
                Navigator.of(context).pop();
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  category.name,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isUnlocked ? null : Style.textColorSecondary,
                  ),
                ),
              ),
              const CachedImage(
                assetPath: 'assets/media/skills/combat/combat.png',
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(levelRange),
              const SizedBox(width: 12),
              CurrencyListDisplay.fromCosts(
                rollCost,
                canAfford: canAffordMap,
                emptyText: 'Free',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
