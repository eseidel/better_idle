import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/action_grid.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

/// Harvesting (harvestingMenu.js): a vein per card, with its intensity and
/// what it yields at that intensity. Tap a vein to start or stop.
class HarvestingPage extends StatefulWidget {
  const HarvestingPage({super.key});

  @override
  State<HarvestingPage> createState() => _HarvestingPageState();
}

class _HarvestingPageState extends State<HarvestingPage> {
  static const Skill skill = Skill.harvesting;
  Realm? _realm;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final realms = state.realmsForSkill(skill);
    final skillState = state.skillState(skill);
    if (realms.isEmpty) {
      return const GameScaffold(
        title: Text('Harvesting'),
        body: Center(child: Text('Harvesting opens with the Abyssal Realm')),
      );
    }
    final realm = _realm ??= initialRealm(state, skill);
    final veins = state.registries.harvesting.veins
        .where((v) => v.placement.realm == realm)
        .toList();
    return GameScaffold(
      title: const Text('Harvesting'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          RealmSelector(
            skill: skill,
            realms: realms,
            selected: realm,
            onChanged: (realm) => setState(() => _realm = realm),
          ),
          SkillProgress(skillState: skillState, realm: realm, skill: skill),
          MasteryPoolProgress(skill: skill, realm: realm),
          Expanded(
            // Each realm keeps its own place in the vein list.
            child: RememberedScroll(
              preferenceKey: 'harvestingScroll.${realm.name}',
              builder: (context, controller) => SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.all(8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final vein in veins)
                      SizedBox(width: 340, child: _VeinCell(vein: vein)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VeinCell extends StatelessWidget {
  const _VeinCell({required this.vein});

  final HarvestingVein vein;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    if (!state.meetsLevelRequirements(vein)) {
      return LockedActionCell(action: vein, imageAsset: vein.media);
    }
    final intensity = state.veinIntensity(vein);
    final maximum = state.veinMaxIntensity(vein);
    final percent = intensity / maximum * 100;
    final multiplier = veinQuantityMultiplier(
      intensity: intensity,
      maximum: maximum,
    );
    final canToggle =
        (state.canStartAction(vein) || state.isActionActive(vein)) &&
        !state.isStunned;
    return UnlockedActionCell(
      action: vein,
      onTap: canToggle
          ? () => context.dispatch(ToggleActionAction(action: vein))
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            vein.name,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          XpBadgesRow(action: vein),
          const SizedBox(height: 8),
          Text(
            'Intensity ${percent.toStringAsFixed(1)}% '
            '($intensity / $maximum) · ×$multiplier',
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: intensity / maximum),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              for (final product in vein.products)
                _ProductChip(
                  product: product,
                  yields: product.minIntensityPercent <= percent,
                ),
            ],
          ),
          const SizedBox(height: 8),
          ActionProgressBar(action: vein),
        ],
      ),
    );
  }
}

/// A vein product and the intensity it needs, dimmed until reached.
class _ProductChip extends StatelessWidget {
  const _ProductChip({required this.product, required this.yields});

  final HarvestingProduct product;
  final bool yields;

  @override
  Widget build(BuildContext context) {
    final item = context.state.registries.items.byId(product.itemId);
    return Opacity(
      opacity: yields ? 1 : 0.4,
      child: Tooltip(
        message:
            '${item.name}: needs ${product.minIntensityPercent}% intensity',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ItemImage(item: item, size: 24),
            const SizedBox(width: 2),
            Text(
              '${product.minIntensityPercent}%',
              style: const TextStyle(color: Style.textColorSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
