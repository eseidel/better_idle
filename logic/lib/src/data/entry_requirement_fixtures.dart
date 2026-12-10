import 'package:logic/src/data/combat.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/state.dart';

/// Test fixtures for meeting a [CombatZone]'s entry requirements, shared by
/// the logic and ui tests through `package:logic/testing.dart`.
extension EntryRequirementFixtures on GlobalState {
  /// This state with every skill level, dungeon completion and shop purchase
  /// [zone] asks for, so a fight there can start.
  GlobalState meetingEntryRequirementsOf(CombatZone zone) {
    var state = this;
    for (final req in zone.entryRequirements) {
      switch (req) {
        case SkillLevelRequirement(:final skill, :final level):
          final current = state.skillState(skill);
          if (current.skillLevel >= level) continue;
          state = state.copyWith(
            skillStates: {
              ...state.skillStates,
              skill: current.copyWith(xp: startXpForLevel(level)),
            },
          );
        case DungeonCompletionRequirement(:final dungeonId, :final count):
          state = state.copyWith(
            dungeonCompletions: {...state.dungeonCompletions, dungeonId: count},
          );
        case ShopPurchaseRequirement(:final purchaseId, :final count):
          state = state.copyWith(
            shop: state.shop.withPurchase(purchaseId, count: count),
          );
        default:
          throw UnimplementedError('Cannot meet $req in a fixture');
      }
    }
    return state;
  }
}
