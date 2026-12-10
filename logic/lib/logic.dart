/// Game logic for better_idle - pure Dart, no Flutter dependencies.
library;

// Core types
export 'src/achievement_tracking.dart';
export 'src/action_state.dart';
// Activity (new model)
export 'src/activity/active_activity.dart';
export 'src/activity/combat_context.dart';
export 'src/activity/mining_persistent_state.dart';
export 'src/agility_state.dart';
export 'src/archaeology.dart';
export 'src/archaeology_state.dart';
export 'src/astrology_state.dart';
export 'src/bonfire_state.dart';
export 'src/cartography.dart';
export 'src/cartography_state.dart';
export 'src/combat_effects/effect_contributions.dart' show EffectContributions;
export 'src/combat_effects/effect_display.dart';
export 'src/combat_effects/effects_state.dart'
    show ActiveEffect, CombatEffectsState, CombatSide, CombatantEffects;
export 'src/combat_effects/special_attacks.dart'
    show CombatAttacksState, SpecialAttackProgress;
export 'src/combat_magic.dart';
export 'src/combat_stats.dart';
export 'src/completion.dart';
export 'src/consume_ticks.dart';
export 'src/cooking_state.dart';
export 'src/data/achievements.dart';
export 'src/data/action_id.dart';
// Data
export 'src/data/actions.dart';
export 'src/data/astrology.dart';
export 'src/data/cache.dart';
export 'src/data/combat.dart';
export 'src/data/combat_effects/combat_effect.dart'
    show CombatEffect, CombatPassive;
export 'src/data/combat_effects/combat_effect_registry.dart'
    show CombatEffectRegistry;
export 'src/data/combat_effects/special_attack.dart'
    show AttackChance, AttackSelection, SpecialAttack;
export 'src/data/combat_spells.dart';
export 'src/data/currency.dart';
export 'src/data/damage_type.dart';
export 'src/data/farming.dart';
export 'src/data/fishing.dart';
export 'src/data/game_mode.dart';
export 'src/data/item_synergies.dart';
export 'src/data/item_upgrades.dart';
export 'src/data/items.dart';
export 'src/data/melvor_data.dart';
export 'src/data/melvor_id.dart';
export 'src/data/pets.dart';
export 'src/data/prayer.dart';
export 'src/data/readables.dart';
export 'src/data/realm.dart';
export 'src/data/registries.dart';
export 'src/data/shop.dart';
export 'src/data/slayer.dart';
export 'src/data/summoning.dart';
export 'src/data/summoning_synergy.dart';
export 'src/data/township.dart';
export 'src/data/xp.dart';
export 'src/familiar_attack.dart';
export 'src/food_healing.dart';
export 'src/golbin_raid/raid_data.dart';
export 'src/golbin_raid/raid_engine.dart';
export 'src/golbin_raid/raid_rules.dart';
export 'src/golbin_raid/raid_state.dart';
export 'src/mining_veins.dart';
export 'src/plot_state.dart';
export 'src/prayer_state.dart';
export 'src/progress_at.dart';
export 'src/state.dart';
export 'src/state_update_builder.dart';
export 'src/strings.dart';
export 'src/summoning_state.dart';
export 'src/tick.dart';
export 'src/township_state.dart';
export 'src/township_update.dart';
// Types
export 'src/types/bank_tabs.dart';
export 'src/types/combat_event_state.dart';
export 'src/types/drop.dart';
export 'src/types/equipment.dart';
export 'src/types/enemy_modifiers.dart';
export 'src/types/equipment_sets.dart';
export 'src/types/equipment_slot.dart';
export 'src/types/gameplay_settings.dart';
export 'src/types/gravestone.dart';
export 'src/types/health.dart';
export 'src/types/inventory.dart';
export 'src/types/loot_state.dart';
export 'src/types/mastery.dart';
export 'src/types/mastery_pool_bonus.dart';
export 'src/types/mastery_unlock.dart';
export 'src/types/modifier.dart';
export 'src/types/modifier_metadata.dart';
export 'src/types/modifier_names.dart';
export 'src/types/modifier_provider.dart';
export 'src/types/modifier_table.dart';
export 'src/types/open_result.dart';
export 'src/types/potion_upgrade_result.dart';
export 'src/types/slayer_task.dart';
export 'src/types/spell_selection.dart';
export 'src/types/statistics.dart';
export 'src/types/stunned.dart';
export 'src/types/time_away.dart';
