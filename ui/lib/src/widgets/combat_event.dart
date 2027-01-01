import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/description_text.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/style.dart';

const _eventIconPath = 'assets/media/skills/combat/impending_darkness.png';

/// What the event passive [id] does, one line each.
List<String> _describePassive(MelvorId id, GlobalState state) =>
    describePassive(
      state.registries.combatEffects.passive(id),
      modifierMetadata: state.registries.modifierMetadata,
      effects: state.registries.combatEffects,
      numberMultiplier: state.numberMultiplier,
    );

/// Asks before starting [dungeon]'s combat event: dying or stopping ends
/// it (Melvor: `CombatManager.showStartEventModal`). Pops true to start.
class StartCombatEventDialog extends StatelessWidget {
  const StartCombatEventDialog({required this.dungeon, super.key});

  final Dungeon dungeon;

  @override
  Widget build(BuildContext context) {
    final isPermadeath = context.state.gameMode.isPermadeath;
    return AlertDialog(
      title: const Text('Start the Event'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You are about to begin ${dungeon.name}.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Defeat every monster in the event Slayer Areas and fight your '
              'way through 5 stages. Before each stage you pick a passive '
              'that strengthens every event enemy.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Dying or stopping the event ends it, losing all progress.',
              style: TextStyle(color: Style.errorColor),
            ),
            if (isPermadeath) ...[
              const SizedBox(height: 8),
              const Text('Dying during this event will not end your save.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Start'),
        ),
      ],
    );
  }
}

/// Asks before giving up the running combat event
/// (Melvor: `CombatManager.showStopEventModal`). Pops true to stop.
class StopCombatEventDialog extends StatelessWidget {
  const StopCombatEventDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Stop Event'),
      content: const Text(
        'Stopping the event will lose all current progress in it. '
        'Are you sure?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Style.errorColor,
            foregroundColor: Style.buttonForegroundLight,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Stop Event'),
        ),
      ],
    );
  }
}

/// The running combat event: its stage, the passive to pick or the areas
/// left to fight, the enemy passives picked so far, and a way to stop it.
class CombatEventCard extends StatelessWidget {
  const CombatEventCard({required this.eventState, super.key});

  final CombatEventState eventState;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final registries = state.registries;
    final event = registries.combat.eventById(eventState.eventId);
    final dungeon = registries.combat.dungeonForEvent(event);
    final reward = registries.items.byId(event.itemRewardIds[eventState.stage]);
    final heading = Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CachedImage(
                  assetPath: dungeon?.media ?? _eventIconPath,
                  size: 24,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    dungeon?.name ?? event.id.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text('Stage ${eventState.stage + 1} of ${event.stageCount}'),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Text(
                  'Stage reward: ',
                  style: TextStyle(color: Style.textColorSecondary),
                ),
                ItemImage(item: reward, size: 20),
                const SizedBox(width: 4),
                Flexible(child: Text(reward.name)),
              ],
            ),
            const Divider(),
            if (eventState.isChoosingPassive && eventState.stage > 0) ...[
              _StageClearedNotice(
                reward: registries.items.byId(
                  event.itemRewardIds[eventState.stage - 1],
                ),
              ),
              const Divider(),
            ],
            if (eventState.isChoosingPassive) ...[
              Text('Select an Enemy Passive', style: heading),
              const Text(
                'Every event enemy gains the passive you pick.',
                style: TextStyle(color: Style.textColorSecondary),
              ),
              const SizedBox(height: 8),
              for (final id in eventState.offeredPassiveIds)
                _PassiveOption(passiveId: id),
            ] else ...[
              Text('Event Areas', style: heading),
              for (final areaId in event.slayerAreaIds)
                if (eventState.areaLengths[areaId] case final length?)
                  _EventAreaTile(
                    area: registries.slayer.areas.byId(areaId)!,
                    length: length,
                    hasBoss: eventState.atLastArea,
                    bossName: registries.combat
                        .monsterById(event.bossForStage(eventState.stage))
                        .name,
                  ),
            ],
            if (eventState.passiveIds.isNotEmpty) ...[
              const Divider(),
              Text('Event Enemy Passives', style: heading),
              for (final id in eventState.passiveIds)
                for (final line in _describePassive(id, state))
                  Text(line, style: const TextStyle(color: Style.errorColor)),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Style.errorColor,
                ),
                onPressed: () => _confirmStop(context),
                child: const Text('Stop Event'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmStop(BuildContext context) async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (_) => const StopCombatEventDialog(),
    );
    if (stop != true || !context.mounted) return;
    context.dispatch(StopCombatEventAction());
  }
}

/// The previous stage's reward, shown until the next stage's passive is
/// picked (Melvor: `CombatManager.fireEventStageCompletionModal`, which
/// fires just before the passive choice).
///
/// The last stage needs no notice here: clearing it ends the event, and
/// the toast shows its reward.
class _StageClearedNotice extends StatelessWidget {
  const _StageClearedNotice({required this.reward});

  final Item reward;

  @override
  Widget build(BuildContext context) {
    final description = reward.description;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Bane has fled!',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const Text(
          'In his wake you have found:',
          style: TextStyle(color: Style.textColorSecondary),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            ItemImage(item: reward, size: 32),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reward.name,
                    style: const TextStyle(color: Style.successColor),
                  ),
                  if (description != null)
                    Text.rich(
                      descriptionSpan(description),
                      style: const TextStyle(color: Style.textColorSecondary),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One offered passive; tapping it picks it.
class _PassiveOption extends StatelessWidget {
  const _PassiveOption({required this.passiveId});

  final MelvorId passiveId;

  @override
  Widget build(BuildContext context) {
    final lines = _describePassive(passiveId, context.state);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          key: ValueKey('event-passive-${passiveId.localId}'),
          style: OutlinedButton.styleFrom(
            foregroundColor: Style.errorColor,
            padding: const EdgeInsets.all(12),
          ),
          onPressed: () => context.dispatch(
            ChooseCombatEventPassiveAction(passiveId: passiveId),
          ),
          child: Column(children: [for (final line in lines) Text(line)]),
        ),
      ),
    );
  }
}

/// An event area still to clear this stage, with its monster count and a
/// button to fight through it.
class _EventAreaTile extends StatelessWidget {
  const _EventAreaTile({
    required this.area,
    required this.length,
    required this.hasBoss,
    required this.bossName,
  });

  final SlayerArea area;
  final int length;
  final bool hasBoss;
  final String bossName;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final unmet = state.unmetEntryRequirements(area);
    final isActive = state.activeSlayerAreaId == area.id;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      tileColor: isActive ? Style.activeColorLight : null,
      leading: CachedImage(assetPath: area.media, size: 32),
      title: Text(area.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasBoss ? '$length monsters, then $bossName' : '$length monsters',
          ),
          if (unmet.isNotEmpty)
            UnmetRequirements(
              requirements: unmet,
              registries: state.registries,
            ),
        ],
      ),
      trailing: isActive
          ? const Icon(Icons.flash_on, color: Style.activeColor)
          : ElevatedButton(
              key: ValueKey('event-area-${area.id.localId}'),
              onPressed: state.isStunned || unmet.isNotEmpty
                  ? null
                  : () => context.dispatch(
                      StartCombatEventAreaAction(area: area),
                    ),
              child: const Text('Fight'),
            ),
    );
  }
}
