import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/recent_skills.dart';
import 'package:ui/src/widgets/style.dart';

/// Asset path for the empty potion icon.
const _emptyPotionAsset = 'assets/media/skills/herblore/potion_empty.png';

/// A button that displays the potion of the skill on screen (if any) and
/// opens a dialog to select potions for it.
///
/// The skill is the page's own (Combat for the combat page), so a potion
/// can be set before starting; elsewhere it is the running skill, as in
/// Melvor.
class PotionButton extends StatelessWidget {
  const PotionButton({super.key});

  /// The skill whose potion the button shows on the page at [path].
  static Skill? skillFor(GlobalState state, String? path) {
    final pageSkill = path == null ? null : RecentSkills.forPath(path);
    if (pageSkill == null) return state.potionSkill();
    return pageSkill.isCombatSkill ? Skill.combat : pageSkill;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final path = GoRouter.maybeOf(
      context,
    )?.routerDelegate.currentConfiguration.uri.path;
    final activeSkill = skillFor(state, path);

    // Find the selected potion for the active skill.
    Item? activePotion;
    var chargesRemaining = 0;
    if (activeSkill != null) {
      final potionId = state.selectedPotions[activeSkill.id];
      if (potionId != null) {
        activePotion = state.registries.items.byId(potionId);
        chargesRemaining = state.currentPotionChargesRemaining(activeSkill.id);
      }
    }

    // Check if there are any potions available for the active skill.
    final hasAvailable =
        activeSkill != null &&
        state.inventory.items.any(
          (stack) =>
              stack.item.isPotion && stack.item.potionAction == activeSkill.id,
        );

    final isEnabled = activePotion != null || hasAvailable;

    return IconButton(
      icon: activePotion != null
          ? Badge(
              label: Text('$chargesRemaining'),
              child: SizedBox(
                width: 24,
                height: 24,
                child: ItemImage(item: activePotion, size: 24),
              ),
            )
          : Opacity(
              opacity: isEnabled ? 1.0 : 0.4,
              child: const SizedBox(
                width: 24,
                height: 24,
                child: CachedImage(assetPath: _emptyPotionAsset, size: 24),
              ),
            ),
      tooltip: 'Potions',
      onPressed: isEnabled
          ? () => showDialog<void>(
              context: context,
              builder: (_) => PotionSelectionDialog(skill: activeSkill!),
            )
          : null,
    );
  }
}

/// A dialog that displays potion selection options for the active skill.
class PotionSelectionDialog extends StatelessWidget {
  const PotionSelectionDialog({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final skillId = skill.id;
    final selectedPotionId = state.selectedPotions[skillId];

    // The potion in use and the skill's potions in the bank.
    final potions = <Item>[?state.selectedPotionForSkill(skillId)];
    for (final stack in state.inventory.items) {
      final item = stack.item;
      if (item.isPotion &&
          item.potionAction == skillId &&
          item.id != selectedPotionId) {
        potions.add(item);
      }
    }

    // Sort by tier (higher first).
    potions.sort((a, b) => (b.potionTier ?? 0).compareTo(a.potionTier ?? 0));

    return AlertDialog(
      title: Text('${skill.name} Potions'),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // "None" option to clear selection.
            ListTile(
              dense: true,
              leading: const Icon(Icons.block, size: 20),
              title: const Text('None'),
              selected: selectedPotionId == null,
              onTap: () {
                context.dispatch(ClearPotionSelectionAction(skillId));
                Navigator.of(context).pop();
              },
            ),
            const Divider(),
            // Available potions.
            for (final potion in potions)
              _PotionTile(
                potion: potion,
                skillId: skillId,
                isSelected: selectedPotionId == potion.id,
              ),
            if (potions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  'No potions in inventory',
                  style: TextStyle(
                    fontSize: 12,
                    color: Style.textColorSecondary,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            const Divider(),
            // Melvor's auto-reuse checkbox (PotionManager.autoReuseActions).
            SwitchListTile(
              dense: true,
              title: const Text('Drink another when it runs out'),
              value: state.potionAutoReuses(skillId),
              onChanged: (reuse) => context.dispatch(
                SetPotionAutoReuseAction(skillId, reuse: reuse),
              ),
            ),
          ],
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

/// A tile displaying a single potion option.
class _PotionTile extends StatelessWidget {
  const _PotionTile({
    required this.potion,
    required this.skillId,
    required this.isSelected,
  });

  final Item potion;
  final MelvorId skillId;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final count = state.inventory.countOfItem(potion);
    final charges = state.potionDisplayCharges(potion);
    final inBank = '$count in bank ($charges charges each)';

    // Tapping drinks a bottle, so a potion with none in the bank can't be.
    return ListTile(
      dense: true,
      leading: ItemImage(item: potion, size: 24),
      title: Text(potion.name),
      subtitle: Text(
        isSelected
            ? '${state.currentPotionChargesRemaining(skillId)} charges left, '
                  '$inBank'
            : inBank,
      ),
      selected: isSelected,
      enabled: count > 0,
      trailing: isSelected ? const Icon(Icons.check, size: 20) : null,
      onTap: () {
        context.dispatch(SelectPotionAction(skillId, potion.id));
        Navigator.of(context).pop();
      },
    );
  }
}
