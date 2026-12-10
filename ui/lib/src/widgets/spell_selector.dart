import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/cost_row.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/style.dart';

/// Picks the combat spells cast while attacking with magic: the attack spell
/// and an optional aura and curse, with their rune costs and how many
/// attacks the bank can pay for.
///
/// Each slot shows the current pick; one tap opens a sheet listing every
/// spell, and a second picks one. Picks are remembered in the save.
class SpellSelector extends StatelessWidget {
  const SpellSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final modifiers = state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final castsAttackSpells = state.attackStyle.combatType == CombatType.magic;
    final attackSpell = state.attackSpell;
    final aura = state.activeAura;
    final casts = state.castsRemaining(modifiers);
    final hasComboRecipes = state.registries.spells.attackSpells.any(
      (s) => s.combinationRunes != null,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Spells',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (casts != null) _CastsRemaining(casts: casts),
              ],
            ),
            if (castsAttackSpells) ...[
              const SizedBox(height: 8),
              _SpellSlot(
                label: 'Attack',
                spell: attackSpell,
                modifiers: modifiers,
                onTap: () => _pickAttackSpell(context),
              ),
            ],
            const SizedBox(height: 8),
            _SpellSlot(
              label: 'Aura',
              spell: aura,
              modifiers: modifiers,
              emptyText: _emptyText(
                state,
                state.registries.spells.aura,
                state.spellSelection.auraId,
                allowed: state.canAura,
              ),
              onTap: () => _pickAura(context),
            ),
            const SizedBox(height: 8),
            _SpellSlot(
              label: 'Curse',
              spell: state.activeCurse,
              modifiers: modifiers,
              emptyText: _emptyText(
                state,
                state.registries.spells.curse,
                state.spellSelection.curseId,
                allowed: state.canCurse,
              ),
              onTap: () => _pickCurse(context),
            ),
            if (hasComboRecipes)
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Use combination runes'),
                value: state.spellSelection.useCombinationRunes,
                onChanged: (enabled) => context.dispatch(
                  SetUseCombinationRunesAction(enabled: enabled),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// What [book] rules out, as Melvor's spellbook menu says, or null.
  static String? _spellbookNote(Spellbook book) {
    final notes = [
      if (!book.allowCurses) 'no curses',
      if (!book.allowAuras) 'no auras',
      if (!book.allowDamageModifiers) 'no damage bonuses',
      if (!book.allowSpecialAttacks) 'no weapon special attacks',
    ];
    if (notes.isEmpty) return null;
    final text = notes.join(', ');
    return '${text[0].toUpperCase()}${text.substring(1)}.';
  }

  /// Why an optional slot is empty: none picked ([id] is null), or the
  /// pick can't be used now; [allowed] says whether the attack and
  /// spellbook permit the slot at all.
  static String _emptyText(
    GlobalState state,
    CombatSpell? Function(MelvorId) lookup,
    MelvorId? id, {
    required bool allowed,
  }) {
    if (id == null) return 'None';
    final picked = lookup(id);
    if (picked == null) return 'None';
    if (!allowed) {
      return state.attackStyle.combatType == CombatType.magic
          ? '${picked.name} (not with this spellbook)'
          : '${picked.name} (needs a magic attack)';
    }
    return '${picked.name} (unavailable)';
  }

  Future<void> _pickAttackSpell(BuildContext context) async {
    final state = context.state;
    final spells = state.registries.spells;
    final picked = await showModalBottomSheet<_Pick<AttackSpell>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SpellPickerSheet<AttackSpell>(
        title: 'Attack Spell',
        state: state,
        sections: [
          for (final book in spells.spellbooks)
            if (spells.attackSpellsIn(book).isNotEmpty)
              (
                name: book.name,
                note: _spellbookNote(book),
                spells: spells.attackSpellsIn(book),
              ),
        ],
        selected: state.attackSpell,
      ),
    );
    final spell = picked?.spell;
    if (spell == null || !context.mounted) return;
    await context.dispatch(SelectAttackSpellAction(spell: spell));
  }

  Future<void> _pickAura(BuildContext context) async {
    final state = context.state;
    final picked = await showModalBottomSheet<_Pick<AuraSpell>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SpellPickerSheet<AuraSpell>(
        title: 'Aura',
        state: state,
        sections: [
          (name: 'Auras', note: null, spells: state.registries.spells.auras),
        ],
        selected: state.activeAura,
        allowNone: true,
      ),
    );
    if (picked == null || !context.mounted) return;
    await context.dispatch(SelectAuraAction(aura: picked.spell));
  }

  Future<void> _pickCurse(BuildContext context) async {
    final state = context.state;
    final picked = await showModalBottomSheet<_Pick<CurseSpell>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SpellPickerSheet<CurseSpell>(
        title: 'Curse',
        state: state,
        sections: [
          (name: 'Curses', note: null, spells: state.registries.spells.curses),
        ],
        selected: state.activeCurse,
        allowNone: true,
      ),
    );
    if (picked == null || !context.mounted) return;
    await context.dispatch(SelectCurseAction(curse: picked.spell));
  }
}

/// A choice from a picker sheet; [spell] is null for "None".
class _Pick<T extends CombatSpell> {
  const _Pick(this.spell);
  final T? spell;
}

class _CastsRemaining extends StatelessWidget {
  const _CastsRemaining({required this.casts});

  final int casts;

  @override
  Widget build(BuildContext context) {
    final color = casts == 0
        ? Style.errorColor
        : casts < 50
        ? Style.warningColor
        : Style.textColorSecondary;
    return Text(
      casts == 1 ? '1 cast left' : '$casts casts left',
      style: TextStyle(fontSize: 13, color: color),
    );
  }
}

/// The rune cost of one cast of [spell], colored by whether it is held.
class _RuneCost extends StatelessWidget {
  const _RuneCost({required this.spell, required this.modifiers});

  final CombatSpell spell;
  final ModifierAccessors modifiers;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final items = state.registries.items;
    return CostRow(
      iconSize: 14,
      spacing: 8,
      itemCosts: [
        for (final MapEntry(key: rune, value: count)
            in state.runeCost(spell, modifiers).entries)
          (items.byId(rune), count, state.inventory.countById(rune) >= count),
      ],
    );
  }
}

/// One selection slot (attack or aura): the current pick and its runes.
class _SpellSlot extends StatelessWidget {
  const _SpellSlot({
    required this.label,
    required this.spell,
    required this.modifiers,
    required this.onTap,
    this.emptyText = 'None',
  });

  final String label;
  final CombatSpell? spell;
  final ModifierAccessors modifiers;
  final VoidCallback onTap;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final spell = this.spell;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: Style.cellBorderColor),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: Text(
                label,
                style: const TextStyle(color: Style.textColorSecondary),
              ),
            ),
            if (spell != null) ...[
              CachedImage(assetPath: spell.media, size: 28),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(spell?.name ?? emptyText),
                  if (spell != null) ...[
                    const SizedBox(height: 2),
                    _RuneCost(spell: spell, modifiers: modifiers),
                  ],
                ],
              ),
            ),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}

/// Lists spells by section for picking one. Spells the player can't cast
/// are shown dimmed with the reason.
class _SpellPickerSheet<T extends CombatSpell> extends StatelessWidget {
  const _SpellPickerSheet({
    required this.title,
    required this.state,
    required this.sections,
    required this.selected,
    this.allowNone = false,
  });

  final String title;
  final GlobalState state;

  /// Each section's heading, a note on its rules, and its spells.
  final List<({String name, String? note, List<T> spells})> sections;
  final T? selected;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    final modifiers = state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        children: [
          ListTile(
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          if (allowNone)
            ListTile(
              title: const Text('None'),
              trailing: selected == null ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop(_Pick<T>(null)),
            ),
          for (final (:name, :note, :spells) in sections) ...[
            if (sections.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  name,
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
              ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  note,
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
              ),
            for (final spell in spells)
              _SpellTile(
                spell: spell,
                state: state,
                modifiers: modifiers,
                isSelected: spell == selected,
                onTap: () => Navigator.of(context).pop(_Pick<T>(spell)),
              ),
          ],
        ],
      ),
    );
  }
}

class _SpellTile extends StatelessWidget {
  const _SpellTile({
    required this.spell,
    required this.state,
    required this.modifiers,
    required this.isSelected,
    required this.onTap,
  });

  final CombatSpell spell;
  final GlobalState state;
  final ModifierAccessors modifiers;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final spell = this.spell;
    final lockReason = spellLockReason(state, spell);
    final detail = switch (spell) {
      AttackSpell(:final maxHit) => 'Max hit ${(maxHit * 10).round()}',
      AuraSpell() => _describeAura(spell),
      CurseSpell() => '',
    };
    return Opacity(
      opacity: lockReason == null ? 1 : 0.5,
      child: ListTile(
        enabled: lockReason == null,
        leading: CachedImage(assetPath: spell.media, size: 32),
        title: Text('${spell.name}  (Lv ${spell.level})'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (lockReason != null)
              Text(
                lockReason,
                style: TextStyle(color: Style.unmetRequirementColor),
              )
            else if (detail.isNotEmpty)
              Text(detail),
            _RuneCost(spell: spell, modifiers: modifiers),
          ],
        ),
        trailing: isSelected ? const Icon(Icons.check) : null,
        onTap: onTap,
      ),
    );
  }

  String _describeAura(AuraSpell aura) => state.registries.modifierMetadata
      .describeModifiers(aura.modifiers)
      .join(', ');
}

/// Why the player can't cast [spell], or null if they can.
@visibleForTesting
String? spellLockReason(GlobalState state, CombatSpell spell) {
  final magic = state.skillState(Skill.magic);
  if (magic.skillLevel < spell.level) {
    return 'Requires Magic level ${spell.level}';
  }
  if (magic.abyssalLevel < spell.abyssalLevel) {
    return 'Requires Abyssal Magic level ${spell.abyssalLevel}';
  }
  if (spell is AttackSpell) {
    final book = state.registries.spells.spellbookOf(spell);
    if (!state.canUseSpellbook(book)) {
      final damage = state.registries.damageTypes[state.playerDamageType];
      return "Can't be cast with ${damage.name}";
    }
  }
  final itemId = spell.requiredItemId;
  if (itemId != null &&
      !state.equipment.gearSlots.values.any((i) => i.id == itemId)) {
    final name = state.registries.items.maybeById(itemId)?.name ?? itemId;
    return 'Requires $name equipped';
  }
  for (final req in spell.requirements) {
    if (!req.isMet(state)) return describeRequirement(req, state.registries);
  }
  return null;
}
