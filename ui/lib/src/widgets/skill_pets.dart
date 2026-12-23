import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/pet_found_dialog.dart';
import 'package:ui/src/widgets/style.dart';

/// The pets [skill]'s actions can find, as small icons for a skill page's
/// app bar (Melvor's skill header pets).
///
/// A found pet shows its art and opens its details; one not yet found is a
/// question mark, as in the completion log, since the art is the reward.
/// Rebuilds only when a pet is found, not on every tick.
class SkillPets extends StatelessWidget {
  const SkillPets({required this.skill, super.key});

  final Skill skill;

  static const double _size = 20;

  @override
  Widget build(BuildContext context) {
    final found = context.select((state) => state.unlockedPets);
    final pets = context.read().registries.pets.petsForSkill(skill.id);
    if (pets.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final pet in pets)
          if (found.contains(pet.id))
            _FoundPet(pet: pet)
          else
            const _MissingPet(),
      ],
    );
  }
}

class _FoundPet extends StatelessWidget {
  const _FoundPet({required this.pet});

  final Pet pet;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: pet.name,
      visualDensity: VisualDensity.compact,
      icon: CachedImage(assetPath: pet.media, size: SkillPets._size),
      onPressed: () {
        final state = context.read();
        showDialog<void>(
          context: context,
          builder: (_) => PetFoundDialog(
            pet: pet,
            modifierMetadata: state.registries.modifierMetadata,
            numberMultiplier: state.numberMultiplier,
          ),
        );
      },
    );
  }
}

class _MissingPet extends StatelessWidget {
  const _MissingPet();

  @override
  Widget build(BuildContext context) {
    return const Tooltip(
      message: 'Pet not found yet',
      triggerMode: TooltipTriggerMode.tap,
      child: Padding(
        padding: EdgeInsets.all(4),
        child: Icon(
          Icons.help_outline,
          size: SkillPets._size,
          color: Style.iconColorDefault,
        ),
      ),
    );
  }
}
