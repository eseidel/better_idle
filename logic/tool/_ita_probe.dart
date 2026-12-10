// ignore_for_file: avoid_print
import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';

Future<void> main() async {
  final r = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  for (final skill in Skill.values) {
    final actions = r.actionsForSkill(skill);
    final ita = actions.where((a) => a.id.localId.namespace == 'melvorItA');
    final byRealm = <String, int>{};
    for (final a in ita) {
      final realm = a is Masterable ? a.placement.realm.name : '?';
      byRealm[realm] = (byRealm[realm] ?? 0) + 1;
    }
    print('${skill.name}: ${actions.length} total, ItA $byRealm');
  }
}
