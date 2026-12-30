import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/level_cap_choice.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Every skill's Ancient Relics, found and still to find, with what each
/// gives (Ancient Relics mode), under any level cap pick waiting on the
/// player.
///
/// Melvor shows a skill's relics on that skill's page; here they are all
/// in one place, so the whole collection reads at a glance.
class AncientRelicsPage extends StatelessWidget {
  const AncientRelicsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final relics = state.registries.ancientRelics;
    return GameScaffold(
      title: const Text('Ancient Relics'),
      body: RememberedScroll(
        preferenceKey: 'ancientRelicsScroll',
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(8),
          children: [
            const LevelCapChoiceCard(),
            for (final skill in relics.skills)
              if (state.registries.hasSkill(skill))
                for (final progress in state.relicProgress(skill))
                  RelicSetCard(
                    set: progress.set,
                    found: progress.found,
                    complete: progress.complete,
                  ),
          ],
        ),
      ),
    );
  }
}

/// One skill's relic set: how many are found, and each relic's effects.
class RelicSetCard extends StatelessWidget {
  const RelicSetCard({
    required this.set,
    required this.found,
    required this.complete,
    super.key,
  });

  final AncientRelicSet set;
  final int found;
  final bool complete;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final relics = state.registries.ancientRelics;
    final title = set.realm == Realm.melvor
        ? set.skill.name
        : '${set.skill.name} (${set.realm.name})';
    return Card(
      color: complete ? Style.selectedColorLight : null,
      child: ExpansionTile(
        leading: SkillImage(skill: set.skill, size: 24),
        title: Text(title),
        trailing: Text('$found / ${set.drops.length}'),
        children: [
          for (final drop in set.drops)
            _RelicTile(
              relic: relics.byId(drop.relicId),
              found: state.foundRelics.contains(drop.relicId),
            ),
          _RelicTile(
            relic: relics.byId(set.masterRelicId),
            found: complete,
            note: 'Applies once the other five are found',
          ),
        ],
      ),
    );
  }
}

class _RelicTile extends StatelessWidget {
  const _RelicTile({required this.relic, required this.found, this.note});

  final AncientRelic relic;
  final bool found;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final effects = state.registries.modifierMetadata.describeModifiers(
      relic.modifiers,
      numberMultiplier: state.numberMultiplier,
    );
    return ListTile(
      dense: true,
      leading: Icon(
        found ? Icons.check_circle : Icons.lock_outline,
        color: found ? Style.successColor : Style.textColorSecondary,
      ),
      title: Text(relic.name),
      subtitle: Text([...effects, ?note].join('\n')),
    );
  }
}
