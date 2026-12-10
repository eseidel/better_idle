import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// Modifiers that name the item they give, and so need their items listed
/// before they can be asked for.
const additionalRandomSkillItemChanceName = 'additionalRandomSkillItemChance';
const additionalRandomSkillItemChancePerIntervalName =
    'additionalRandomSkillItemChancePerInterval';
const flatAdditionalSkillItemName = 'flatAdditionalSkillItem';
const additionalItemBasedOnPrimaryQuantityChanceName =
    'additionalItemBasedOnPrimaryQuantityChance';

const Set<String> _itemModifiers = {
  additionalRandomSkillItemChanceName,
  additionalRandomSkillItemChancePerIntervalName,
  flatAdditionalSkillItemName,
  additionalItemBasedOnPrimaryQuantityChanceName,
};

/// The items each item-granting modifier names, by skill, gathered from every
/// place the game data uses it (gear, synergies, potions, mastery bonuses).
///
/// Melvor reads these by walking the modifier's entries (`modifiers.query`);
/// here the modifier is asked per item, so the set of items to ask about is
/// found once, when the data loads, and a skill with none costs nothing.
///
/// Entries scoped to a subcategory are left out: nothing evaluates
/// subcategory scopes yet, and listing them would grant their items to every
/// action of the skill.
@immutable
class ModifierItemScopes {
  const ModifierItemScopes._(this._bySkill);

  /// No modifier names any item.
  const ModifierItemScopes.empty() : _bySkill = const {};

  /// Scans the parsed data [dataFiles] for item-scoped entries.
  factory ModifierItemScopes.fromData(List<Map<String, dynamic>> dataFiles) {
    final found = <String, Map<MelvorId, Set<MelvorId>>>{};
    void visit(Object? node) {
      if (node is Map<String, dynamic>) {
        for (final entry in node.entries) {
          final value = entry.value;
          if (_itemModifiers.contains(entry.key) && value is List<dynamic>) {
            _record(found, entry.key, value);
          } else {
            visit(value);
          }
        }
      } else if (node is List<dynamic>) {
        node.forEach(visit);
      }
    }

    dataFiles.forEach(visit);
    return ModifierItemScopes._(found);
  }

  static void _record(
    Map<String, Map<MelvorId, Set<MelvorId>>> found,
    String modifier,
    List<dynamic> entries,
  ) {
    for (final entry in entries) {
      if (entry is! Map<String, dynamic>) continue;
      final skill = entry['skillID'] as String?;
      final item = entry['itemID'] as String?;
      if (skill == null || item == null || entry.containsKey('subcategoryID')) {
        continue;
      }
      found
          .putIfAbsent(modifier, () => {})
          .putIfAbsent(MelvorId.fromJson(skill), () => {})
          .add(MelvorId.fromJson(item));
    }
  }

  final Map<String, Map<MelvorId, Set<MelvorId>>> _bySkill;

  /// The items [modifier] names for [skillId].
  Iterable<MelvorId> itemsFor(String modifier, MelvorId skillId) =>
      _bySkill[modifier]?[skillId] ?? const [];
}
