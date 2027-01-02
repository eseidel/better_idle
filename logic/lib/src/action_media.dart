import 'package:logic/logic.dart';

/// Returns the media path for an action, if available.
/// Different action subclasses store media in different ways.
String? mediaForAction(Masterable action) {
  // Check for specific action types that have media fields.
  if (action is WoodcuttingTree) return action.media;
  if (action is FishingAction) {
    final media = action.media;
    if (media.isNotEmpty) return media;
  }
  if (action is MiningAction) return action.media;
  if (action is ThievingAction) return action.media;
  if (action is AgilityObstacle) return 'assets/media/main/stamina.png';
  if (action is AstrologyAction) return action.media;
  if (action is AltMagicAction) return action.media;
  if (action is FarmingCrop) return action.media;
  // For other action types, return null (no direct media).
  return null;
}

/// Returns the primary item ID for an action (output or input).
/// Used for looking up item images when the action has no direct media.
MelvorId? primaryItemIdForAction(Masterable action) {
  // Check for actions with productId fields.
  if (action is FishingAction) return action.productId;
  if (action is CookingAction) return action.productId;
  if (action is FiremakingAction) return action.logId;
  if (action is SummoningAction) return action.productId;
  if (action is SmithingAction) return action.productId;
  if (action is FletchingAction) return action.productId;
  if (action is CraftingAction) return action.productId;
  if (action is HerbloreAction) return action.productId;
  if (action is RunecraftingAction) return action.productId;
  if (action is FarmingCrop) return action.productId;
  // Fall back to first output or input.
  if (action is! SkillAction) return null;
  if (action.recipe.outputs.isNotEmpty) return action.recipe.outputs.keys.first;
  if (action.recipe.inputs.isNotEmpty) return action.recipe.inputs.keys.first;
  return null;
}

/// The image for [action]: its own, or its primary item's.
String? imageForAction(Masterable action, ItemRegistry items) {
  final media = mediaForAction(action);
  if (media != null && media.isNotEmpty) return media;
  final itemId = primaryItemIdForAction(action);
  return itemId == null ? null : items.byId(itemId).media;
}
