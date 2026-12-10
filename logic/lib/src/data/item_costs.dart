import 'package:logic/src/data/melvor_id.dart';

/// Parses Melvor's `[{id, quantity}]` item list (`itemCosts`,
/// `runesRequired`, `providedRunes` and the like) into quantities by item
/// id, ids defaulting to [namespace].
Map<MelvorId, int> parseItemQuantities(
  List<dynamic>? json, {
  required String namespace,
}) {
  if (json == null) return const {};
  return {
    for (final entry in json.cast<Map<String, dynamic>>())
      MelvorId.fromJsonWithNamespace(
        entry['id'] as String,
        defaultNamespace: namespace,
      ): entry['quantity'] as int,
  };
}
