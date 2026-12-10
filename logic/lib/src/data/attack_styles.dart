import 'package:logic/src/state.dart' show AttackStyle;
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// The modifiers each attack style gives the player while it is selected,
/// from Melvor's `attackStyles` data: hidden levels (`flatHiddenSkillLevel`,
/// e.g. Stab's +6 Attack) and Rapid's `flatAttackInterval`.
///
/// Melvor adds the selected style's modifiers to the player's own
/// (`Player.computeModifiers`), so they apply through the combat modifier
/// provider like any other source.
@immutable
class AttackStyleRegistry {
  const AttackStyleRegistry(this._modifiers);

  const AttackStyleRegistry.empty() : _modifiers = const {};

  final Map<AttackStyle, ModifierDataSet> _modifiers;

  /// The modifiers [style] gives; none if the data doesn't define it.
  ModifierDataSet modifiersFor(AttackStyle style) =>
      _modifiers[style] ?? const ModifierDataSet([]);
}

/// The style a Melvor `attackStyles` id names. The data calls the standard
/// magic style "Magic".
AttackStyle _styleForId(String localId) => switch (localId) {
  'Magic' => AttackStyle.standard,
  _ => AttackStyle.fromJson(localId.toLowerCase()),
};

/// Parses every attack style's modifiers from the data files.
AttackStyleRegistry parseAttackStyles(List<Map<String, dynamic>> dataFiles) {
  final modifiers = <AttackStyle, ModifierDataSet>{};
  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    for (final styleJson
        in data['attackStyles'] as List<dynamic>? ?? const []) {
      final style = styleJson as Map<String, dynamic>;
      modifiers[_styleForId(style['id'] as String)] = ModifierDataSet.fromJson(
        style['modifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      );
    }
  }
  return AttackStyleRegistry(modifiers);
}
