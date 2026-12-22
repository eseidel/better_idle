import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/statistics.dart';
import 'package:meta/meta.dart';

/// Where each item comes from and what uses it: the game's item graph,
/// indexed once per [Registries].
///
/// Melvor leaves this to its wiki; the item sheet shows it so the player can
/// go from an item to whatever makes it in one tap (#896).
@immutable
class ItemSources {
  const ItemSources._({
    required Map<MelvorId, List<SkillAction>> producers,
    required Map<MelvorId, List<SkillAction>> consumers,
    required Map<MelvorId, List<CombatAction>> monsters,
    required Map<MelvorId, List<Item>> containers,
    required Map<MelvorId, List<ShopPurchase>> shop,
    required Map<(Skill, Realm), int> actionCounts,
  }) : _producers = producers,
       _actionCounts = actionCounts,
       _consumers = consumers,
       _monsters = monsters,
       _containers = containers,
       _shop = shop;

  /// The index for [registries], built on first use.
  factory ItemSources.of(Registries registries) =>
      _cache[registries] ??= ItemSources._build(registries);

  factory ItemSources._build(Registries registries) {
    final producers = <MelvorId, List<SkillAction>>{};
    final consumers = <MelvorId, List<SkillAction>>{};
    final actionCounts = <(Skill, Realm), int>{};
    for (final skill in Skill.values) {
      for (final action in registries.actionsForSkill(skill)) {
        actionCounts.update(
          (skill, action.placement.realm),
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        for (final itemId in outputsFor(action).toSet()) {
          producers.putIfAbsent(itemId, () => []).add(action);
        }
        for (final itemId in inputsFor(action).toSet()) {
          consumers.putIfAbsent(itemId, () => []).add(action);
        }
      }
    }
    int byLevel(SkillAction a, SkillAction b) =>
        a.unlockLevel.compareTo(b.unlockLevel);
    // Actions whose recipe outputs the item come before those that only drop
    // it now and then (an ore a thieving target drops).
    for (final MapEntry(key: itemId, value: list) in producers.entries) {
      int rank(SkillAction a) => a.recipe.outputs.containsKey(itemId) ? 0 : 1;
      list.sort(
        (a, b) =>
            rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : byLevel(a, b),
      );
    }
    for (final list in consumers.values) {
      list.sort(byLevel);
    }

    final monsters = <MelvorId, List<CombatAction>>{};
    for (final monster in registries.combat.monsters) {
      final dropped = {
        ?monster.bones?.itemId,
        ...?monster.lootTable?.expectedItems.keys,
      };
      for (final itemId in dropped) {
        monsters.putIfAbsent(itemId, () => []).add(monster);
      }
    }

    final containers = <MelvorId, List<Item>>{};
    for (final item in registries.items.all) {
      final contents = item.dropTable?.expectedItems.keys ?? const [];
      for (final itemId in contents) {
        containers.putIfAbsent(itemId, () => []).add(item);
      }
    }

    final shop = <MelvorId, List<ShopPurchase>>{};
    for (final purchase in registries.shop.all) {
      for (final stack in purchase.contains.items) {
        shop.putIfAbsent(stack.itemId, () => []).add(purchase);
      }
    }

    return ItemSources._(
      producers: producers,
      consumers: consumers,
      monsters: monsters,
      containers: containers,
      shop: shop,
      actionCounts: actionCounts,
    );
  }

  static final Expando<ItemSources> _cache = Expando('ItemSources');

  final Map<MelvorId, List<SkillAction>> _producers;
  final Map<MelvorId, List<SkillAction>> _consumers;
  final Map<MelvorId, List<CombatAction>> _monsters;
  final Map<MelvorId, List<Item>> _containers;
  final Map<MelvorId, List<ShopPurchase>> _shop;
  final Map<(Skill, Realm), int> _actionCounts;

  /// Items an action yields: its outputs and its drops, and the stardust
  /// a constellation finds.
  static Iterable<MelvorId> outputsFor(SkillAction action) sync* {
    yield* action.recipe.outputs.keys;
    for (final drop in action.rewardsForSelection(const NoSelectedRecipe())) {
      yield* drop.expectedItems.keys;
    }
    if (action is AstrologyAction) yield* action.randomItems;
  }

  /// Items an action can use up: its inputs, or those of any of its
  /// alternative recipes.
  static Iterable<MelvorId> inputsFor(SkillAction action) sync* {
    final recipe = action.recipe;
    yield* recipe.inputs.keys;
    for (final alternative in [...?recipe.alternatives]) {
      yield* alternative.inputs.keys;
    }
  }

  /// Skill actions that yield [itemId]: those that output it, then those
  /// that only drop it; each lowest unlock level first.
  List<SkillAction> producersOf(MelvorId itemId) =>
      _producers[itemId] ?? const [];

  /// The skills (in a realm) every one of whose actions yields [itemId],
  /// such as Firemaking for Ash: a skill-wide drop, where listing each
  /// action says nothing the skill's name doesn't. Skills with a single
  /// action are left out; that action names the source better.
  Set<(Skill, Realm)> wholeSkillsProducing(MelvorId itemId) {
    final counts = <(Skill, Realm), int>{};
    for (final action in producersOf(itemId)) {
      counts.update(
        (action.skill, action.placement.realm),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    return {
      for (final MapEntry(:key, value: n) in counts.entries)
        if (n > 1 && n == _actionCounts[key]) key,
    };
  }

  /// Skill actions that use [itemId] up, lowest unlock level first.
  List<SkillAction> consumersOf(MelvorId itemId) =>
      _consumers[itemId] ?? const [];

  /// Monsters that drop [itemId], as loot or as their bones.
  List<CombatAction> monstersDropping(MelvorId itemId) =>
      _monsters[itemId] ?? const [];

  /// Items (chests, bags) that can hold [itemId] when opened.
  List<Item> containersOf(MelvorId itemId) => _containers[itemId] ?? const [];

  /// Shop purchases that give [itemId].
  List<ShopPurchase> shopPurchasesOf(MelvorId itemId) =>
      _shop[itemId] ?? const [];

  /// The sources of [itemId] the player in [state] knows about, in the
  /// order the item sheet lists them, and how many more there are.
  ///
  /// A source the player could know without luck is always known: an
  /// action whose recipe outputs the item, or a shop purchase. A chance one
  /// is known only once the player has found the item, and also:
  ///  - an action's drop: done that action (earned its mastery), so a drop
  ///    one thieving target shares with a tree stays hidden until that
  ///    target is robbed; a skill-wide drop once any of its actions
  ///    has been done;
  ///  - a monster's drop: killed that monster;
  ///  - a chest's contents: opened that chest.
  /// The rest are only counted, so the sheet names no undiscovered source.
  KnownItemSources knownSourcesOf(GlobalState state, MelvorId itemId) {
    final found = state.hasFoundItem(itemId);
    bool knowsAction(SkillAction action) =>
        action.recipe.outputs.containsKey(itemId) ||
        (found &&
            (!action.skill.hasMastery ||
                state.actionState(action.id).masteryXp > 0));

    final known = <ItemSource>[];
    var hidden = 0;
    void add(ItemSource source, {required bool isKnown}) =>
        isKnown ? known.add(source) : hidden++;

    final producers = producersOf(itemId);
    final wholeSkills = wholeSkillsProducing(itemId);
    final listedSkills = <(Skill, Realm)>{};
    for (final action in producers) {
      final key = (action.skill, action.placement.realm);
      if (!wholeSkills.contains(key)) {
        add(ActionItemSource(action), isKnown: knowsAction(action));
      } else if (listedSkills.add(key)) {
        add(
          WholeSkillItemSource(key.$1, key.$2),
          isKnown: producers.any(
            (a) =>
                a.skill == key.$1 &&
                a.placement.realm == key.$2 &&
                knowsAction(a),
          ),
        );
      }
    }
    for (final monster in monstersDropping(itemId)) {
      add(
        MonsterItemSource(monster),
        isKnown: found && state.hasKilledMonster(monster.id.localId),
      );
    }
    for (final container in containersOf(itemId)) {
      add(
        ContainerItemSource(container),
        isKnown:
            found &&
            state.statistics.itemStat(container.id, ItemStat.timesOpened) > 0,
      );
    }
    for (final purchase in shopPurchasesOf(itemId)) {
      add(ShopItemSource(purchase), isKnown: true);
    }
    return KnownItemSources(known: known, hiddenCount: hidden);
  }
}

/// One place an item comes from (see [ItemSources.knownSourcesOf]).
@immutable
sealed class ItemSource {
  const ItemSource();
}

/// A skill action that outputs or drops the item.
final class ActionItemSource extends ItemSource {
  const ActionItemSource(this.action);
  final SkillAction action;
}

/// Every action of [skill] in [realm] yields the item (Ash from
/// Firemaking), so the skill stands in for its actions.
final class WholeSkillItemSource extends ItemSource {
  const WholeSkillItemSource(this.skill, this.realm);
  final Skill skill;
  final Realm realm;
}

/// A monster that drops the item, as loot or as its bones.
final class MonsterItemSource extends ItemSource {
  const MonsterItemSource(this.monster);
  final CombatAction monster;
}

/// A chest or bag that can hold the item.
final class ContainerItemSource extends ItemSource {
  const ContainerItemSource(this.container);
  final Item container;
}

/// A shop purchase that gives the item.
final class ShopItemSource extends ItemSource {
  const ShopItemSource(this.purchase);
  final ShopPurchase purchase;
}

/// The sources of an item a player knows about, and a count of the rest.
@immutable
class KnownItemSources {
  const KnownItemSources({required this.known, required this.hiddenCount});

  /// Sources the player knows, in the item sheet's order.
  final List<ItemSource> known;

  /// Sources the player hasn't discovered yet.
  final int hiddenCount;

  /// Whether the item has no sources at all.
  bool get isEmpty => known.isEmpty && hiddenCount == 0;
}
