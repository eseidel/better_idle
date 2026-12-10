import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

/// Kinds of item the bank can be narrowed to (#895). Melvor's bank filters
/// are settings toggles; here they are one-tap chips above the grid.
enum BankFilter {
  all('All'),
  gear('Gear'),
  food('Food'),
  potions('Potions'),
  runes('Runes'),
  openable('Openable'),
  materials('Materials');

  const BankFilter(this.label);

  final String label;

  /// Where the chosen filter is remembered.
  static const preferenceKey = 'bankFilter';

  /// Whether [item] shows under this filter. Every item falls under exactly
  /// one filter besides [all]; what no other filter claims is a material.
  bool matches(Item item) => this == all || _kindOf(item) == this;

  static BankFilter _kindOf(Item item) {
    if (item.isConsumable) return food;
    if (item.isPotion) return potions;
    if (item.itemType == 'Rune') return runes;
    if (item.isOpenable) return openable;
    if (item.isEquippable) return gear;
    return materials;
  }
}

/// Where an item comes from: the base game or one expansion (Melvor's
/// `bankFilterShow*` expansion toggles, #895).
enum BankSource {
  baseGame('Base game', null),
  throneOfTheHerald('Throne of the Herald', Expansion.throneOfTheHerald),
  atlasOfDiscovery('Atlas of Discovery', Expansion.atlasOfDiscovery),
  intoTheAbyss('Into the Abyss', Expansion.intoTheAbyss);

  const BankSource(this.label, this.expansion);

  final String label;

  /// The expansion, or null for the base game.
  final Expansion? expansion;

  /// Where the chosen source is remembered; absent means every source.
  static const preferenceKey = 'bankSource';

  /// The source [item] belongs to, by its namespace.
  static BankSource of(Item item) {
    final namespace = item.id.namespace;
    for (final source in values) {
      if (source.expansion?.namespace == namespace) return source;
    }
    return baseGame;
  }

  /// Whether [item] comes from this source.
  bool matches(Item item) => of(item) == this;
}

/// Equipment with a combat or XP stat worth finding (Melvor's
/// `bankFilterShow*` stat toggles, `Bank.shouldShowBasedOnFilter`). Melvor
/// hides items that have a stat; here a chip shows only the items that do.
enum BankStat {
  damageReduction('Damage reduction'),
  abyssalResistance('Abyssal resistance'),
  normalDamage('Normal damage'),
  abyssalDamage('Abyssal damage'),
  skillXp('Skill XP'),
  abyssalXp('Abyssal XP');

  const BankStat(this.label);

  final String label;

  /// Where the chosen stat is remembered; absent means any.
  static const preferenceKey = 'bankStat';

  /// Modifiers that make an item count as giving skill XP (Melvor
  /// `EquipmentItem.modifiesSkillXP`).
  static const _skillXpModifiers = {
    'skillXP',
    'halveSkillXP',
    'altMagicSkillXP',
    'nonCombatSkillXP',
    'archaeologyCommonItemSkillXP',
  };

  /// Melvor `EquipmentItem.modifiesAbyssalXP`.
  static const _abyssalXpModifiers = {'abyssalSkillXP', 'abyssalCombatSkillXP'};

  /// Whether [item] has this stat. Only equipment does; damage types are
  /// only for weapons (Melvor `WeaponItem.damageType`).
  bool matches(Item item) {
    if (!item.isEquippable) return false;
    bool modifies(Set<String> names) =>
        item.modifiers.modifiers.any((m) => names.contains(m.name));
    final isWeapon = item.attackType != null;
    return switch (this) {
      damageReduction => item.equipmentStats.resistance(DamageType.normal) != 0,
      abyssalResistance =>
        item.equipmentStats.resistance(DamageType.abyssal) != 0,
      normalDamage => isWeapon && item.damageType == DamageType.normal,
      abyssalDamage => isWeapon && item.damageType == DamageType.abyssal,
      skillXp => modifies(_skillXpModifiers),
      abyssalXp => modifies(_abyssalXpModifiers),
    };
  }
}

/// A row of chips, one per [BankFilter] that has items in [stacks], plus
/// All, then one per [BankSource] when the bank holds items from more than
/// one, then one per [BankStat] some banked item has. Hidden when there is
/// nothing to choose between.
class BankFilterChips extends StatelessWidget {
  const BankFilterChips({
    required this.stacks,
    required this.selected,
    required this.onSelected,
    this.source,
    this.onSourceSelected,
    this.stat,
    this.onStatSelected,
    super.key,
  });

  /// The stacks the filters would narrow, to hide filters with nothing in
  /// them.
  final List<ItemStack> stacks;
  final BankFilter selected;
  final ValueChanged<BankFilter> onSelected;

  /// The chosen source, or null for every source.
  final BankSource? source;

  /// Called with the tapped source, or null when the chosen one is tapped
  /// again to clear it. No source chips without it.
  final ValueChanged<BankSource?>? onSourceSelected;

  /// The chosen stat, or null for any.
  final BankStat? stat;

  /// Called with the tapped stat, or null when the chosen one is tapped
  /// again. No stat chips without it.
  final ValueChanged<BankStat?>? onStatSelected;

  @override
  Widget build(BuildContext context) {
    final present = {for (final s in stacks) BankFilter._kindOf(s.item)};
    final filters = [
      for (final filter in BankFilter.values)
        if (filter == BankFilter.all ||
            filter == selected ||
            present.contains(filter))
          filter,
    ];
    final onSource = onSourceSelected;
    final presentSources = {for (final s in stacks) BankSource.of(s.item)};
    final sources = onSource == null
        ? const <BankSource>[]
        : [
            for (final s in BankSource.values)
              if (s == source || presentSources.contains(s)) s,
          ];
    final showSources = sources.length > 1 || source != null;
    final onStat = onStatSelected;
    final stats = onStat == null
        ? const <BankStat>[]
        : [
            for (final s in BankStat.values)
              if (s == stat || stacks.any((st) => s.matches(st.item))) s,
          ];
    if (filters.length <= 2 &&
        selected == BankFilter.all &&
        !showSources &&
        stats.isEmpty) {
      return const SizedBox.shrink();
    }
    Widget chip(String label, {required bool on, required VoidCallback tap}) =>
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(label),
            selected: on,
            onSelected: (_) => tap(),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          for (final filter in filters)
            chip(
              filter.label,
              on: filter == selected,
              tap: () => onSelected(filter),
            ),
          if (showSources && onSource != null)
            ..._toggleGroup(sources, source, onSource, (s) => s.label, chip),
          if (onStat != null)
            ..._toggleGroup(stats, stat, onStat, (s) => s.label, chip),
        ],
      ),
    );
  }

  /// A divider then one chip per option; tapping the chosen one clears it.
  static List<Widget> _toggleGroup<T>(
    List<T> options,
    T? chosen,
    ValueChanged<T?> onChanged,
    String Function(T) label,
    Widget Function(String, {required bool on, required VoidCallback tap}) chip,
  ) => [
    if (options.isNotEmpty) ...[
      const SizedBox(height: 24, child: VerticalDivider()),
      const SizedBox(width: 8),
      for (final option in options)
        chip(
          label(option),
          on: option == chosen,
          tap: () => onChanged(option == chosen ? null : option),
        ),
    ],
  ];
}
