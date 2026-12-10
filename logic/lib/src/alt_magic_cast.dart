import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier_names.dart';

const _holyDustId = MelvorId('melvorF:Holy_Dust');

/// GP an Item Alchemy [spell] pays for [item] (Melvor: `AltMagic.
/// getAlchemyGP`): the item's sale price times the spell's ratio plus
/// `gpFromItemAlchemy`, scaled by Magic's `currencyGain` and rounded down
/// (`Skill.modifyCurrencyReward`, which adds no flat gain for Magic), and
/// never below 1.
int altMagicAlchemyGp(
  Item item,
  AltMagicAction spell,
  ModifierAccessors modifiers,
) {
  final ratio = spell.productionRatio + modifiers.gpFromItemAlchemy;
  final gain = modifiers.currencyGain(
    skillId: Skill.magic.id,
    actionId: null,
    currency: Currency.gp,
  );
  return max(1, (item.sellsFor * ratio * (1 + gain / 100)).floor());
}

/// Adds what one cast of [spell] makes (Melvor: `AltMagic.actionRewards`).
/// Items can double (`getDoublingChance`); GP never does. Returns false if
/// the inventory had no room for the product.
bool addAltMagicProduct(
  StateUpdateBuilder builder,
  AltMagicAction spell,
  ModifierAccessors modifiers,
  Random random,
) {
  final registries = builder.registries;
  final items = registries.items;
  final selection = builder.state.altMagicSelection(spell);
  final MelvorId? productId;
  var quantity = spell.productionRatio.round();
  switch (spell.productKind) {
    case AltMagicProductKind.gp:
      if (selection != null) {
        builder.addCurrency(
          Currency.gp,
          altMagicAlchemyGp(items.byId(selection), spell, modifiers),
        );
      }
      return true;
    case AltMagicProductKind.bar:
      productId = selection;
    case AltMagicProductKind.randomGem:
      productId = registries.drops.randomGems.roll(items, random)?.item.id;
    case AltMagicProductKind.randomSuperiorGem:
      productId = registries.drops.randomSuperiorGems
          ?.roll(items, random)
          .item
          .id;
    case AltMagicProductKind.randomShards:
      final shard = registries.altMagic.randomShards?.roll(items, random).item;
      productId = shard?.id;
      if (shard != null && selection != null) {
        // Shards worth twice the item, twice over (AltMagic.actionRewards).
        final value = 2 * items.byId(selection).sellsFor * 2;
        quantity = max(1, value ~/ max(1, shard.sellsFor));
      }
    case AltMagicProductKind.perfectFood:
      productId = selection == null
          ? null
          : builder.state.perfectFoodFor(selection);
    case AltMagicProductKind.item:
      productId = spell.productId;
    case AltMagicProductKind.magicXp:
      // The XP is part of the cast's base XP (GlobalState.altMagicBaseXp).
      return true;
  }
  if (productId == null) return true;

  if (random.nextDouble() < spell.doublingChance(modifiers)) quantity *= 2;
  if (productId == _holyDustId) {
    quantity += modifiers.flatAdditionalHolyDustFromBlessedOffering;
  }
  return builder.addInventory(
    ItemStack(items.byId(productId), count: quantity),
  );
}
