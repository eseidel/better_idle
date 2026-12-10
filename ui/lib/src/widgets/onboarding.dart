/// Onboarding for new players: a one-time tip the first time each screen
/// opens, and a short "Getting started" path on the bank.
///
/// Melvor teaches through Tutorial Island (tutorialIsland.js): a locked
/// sequence of stages that unlock skills one at a time. Here nothing is
/// locked. Tips are short, skippable, and stop showing on their own once
/// the player has done what they teach, so a returning player never sees
/// them. The path's steps are read from the save (XP, kills, gear), so
/// there is no progress of its own to keep.
library;

import 'package:async_redux/async_redux.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skills.dart';

/// Whether tips are dismissed, and whether the path is hidden. Kept in
/// [UiPreferences]: they are about this device's player, not the save.
abstract final class OnboardingPreferences {
  /// [UiPreferences] key: tips dismissed one at a time, by [PageTip.id].
  static const dismissedKey = 'onboardingDismissedTips';

  /// [UiPreferences] key: every tip and the path turned off.
  static const tipsOffKey = 'onboardingTipsOff';

  /// [UiPreferences] key: the Getting started path hidden.
  static const pathHiddenKey = 'onboardingPathHidden';

  /// Whether tips and the path show at all.
  static bool get tipsEnabled => !(uiPreferences.getBool(tipsOffKey) ?? false);

  /// Turns every tip and the path on or off. Turning them on also brings
  /// back the ones dismissed, so "Show tips" in settings starts over.
  static void setTipsEnabled({required bool enabled}) {
    uiPreferences.setBool(tipsOffKey, value: !enabled);
    if (enabled) {
      uiPreferences
        ..setStringList(dismissedKey, const [])
        ..setBool(pathHiddenKey, value: false);
    }
  }

  static bool isDismissed(String tipId) =>
      uiPreferences.getStringList(dismissedKey)?.contains(tipId) ?? false;

  static void dismiss(String tipId) => uiPreferences.setStringList(
    dismissedKey,
    [...?uiPreferences.getStringList(dismissedKey), tipId],
  );

  static bool get pathHidden => uiPreferences.getBool(pathHiddenKey) ?? false;

  static void hidePath() => uiPreferences.setBool(pathHiddenKey, value: true);
}

/// A one-time tip for a screen.
@immutable
class PageTip {
  const PageTip({
    required this.id,
    required this.title,
    required this.text,
    required this.isRelevant,
  });

  /// The key it is dismissed under.
  final String id;
  final String title;
  final String text;

  /// Whether the player still needs it: false once they have done what it
  /// teaches, so it never shows to someone who knows the screen.
  final bool Function(GlobalState state) isRelevant;
}

bool _untrained(GlobalState state, Skill skill) =>
    state.skillState(skill).xp == 0;

/// What each skill's tip says. Skills without one get [_genericSkillTip].
String? _skillTipText(Skill skill) => switch (skill) {
  Skill.woodcutting =>
    'Tap a tree to start cutting. Actions keep running while the app is '
        'closed, so start one before you leave.',
  Skill.firemaking =>
    'Burn logs from your bank for XP. Tap a log type to start.',
  Skill.fishing =>
    'Tap a fishing spot to start. Cook what you catch to make food for '
        'combat.',
  Skill.cooking =>
    'Turn raw fish into food, which heals you in combat. Pick a recipe '
        'and start cooking.',
  Skill.mining =>
    'Tap a rock to mine it. Rocks run out and come back; smith the ore '
        'into bars.',
  Skill.smithing =>
    'Smelt ore into bars, then bars into weapons and armor. Copper and tin '
        'make bronze.',
  Skill.thieving =>
    'Pickpocket for GP and items. A failed attempt stuns and hurts you, so '
        'equip some food.',
  Skill.fletching => 'Make arrows and bows for Ranged from logs.',
  Skill.crafting => 'Turn leather and gems into armor and jewelry.',
  Skill.herblore => 'Brew potions from herbs. Potions boost skills and combat.',
  Skill.farming =>
    'Plant seeds in a plot and come back when they have grown. Compost '
        'helps crops survive.',
  Skill.runecrafting =>
    'Craft runes from rune essence. Spells are cast with runes.',
  Skill.agility =>
    'Build obstacles into a course. Running it gives XP, GP and passive '
        'bonuses.',
  Skill.summoning =>
    'Make familiar tablets and equip them for bonuses in combat and '
        'skills.',
  Skill.town =>
    'Build a town that makes resources over time, even while you are '
        'away.',
  _ => null,
};

const _genericSkillTip =
    'Tap an action to start it. It keeps running while you are away.';

const _bankTip = PageTip(
  id: 'bank',
  title: 'Your bank',
  text:
      'Everything you gather lands here. Tap an item to sell, eat or equip '
      'it. Open the menu to pick a skill.',
  isRelevant: _neverSold,
);

bool _neverSold(GlobalState state) =>
    state.statistics.generalStat(GeneralStat.itemsSold) == 0;

const _shopTip = PageTip(
  id: 'shop',
  title: 'The shop',
  text:
      'Spend GP on bank space, better tools and upgrades. A better axe or '
      'pickaxe speeds up its skill.',
  isRelevant: _neverBought,
);

bool _neverBought(GlobalState state) =>
    state.statistics.generalStat(GeneralStat.shopPurchases) == 0;

const _combatTip = PageTip(
  id: 'combat',
  title: 'Combat',
  text:
      'Pick a monster to fight. Equip a weapon and food first: you eat '
      'automatically when low, and dying costs an item.',
  isRelevant: _neverKilled,
);

bool _neverKilled(GlobalState state) => state.statistics.totalMonsterKills == 0;

/// The tip for the screen at route [path], or null if it has none.
PageTip? pageTipFor(String path) {
  switch (path) {
    case '/bank':
      return _bankTip;
    case '/shop':
      return _shopTip;
    case '/combat':
      return _combatTip;
  }
  for (final skill in Skill.values) {
    if (skill.isCombatSkill || '/${skill.routeName}' != path) continue;
    return PageTip(
      id: skill.name,
      title: skill.name,
      text: _skillTipText(skill) ?? _genericSkillTip,
      isRelevant: (state) =>
          state.isSkillUnlocked(skill) && _untrained(state, skill),
    );
  }
  return null;
}

/// Shows [path]'s tip over the bottom of [child] the first time the
/// screen opens, until the player dismisses it, skips every tip, or does
/// what it teaches.
class PageTipHost extends StatefulWidget {
  const PageTipHost({required this.path, required this.child, super.key});

  final String path;
  final Widget child;

  @override
  State<PageTipHost> createState() => _PageTipHostState();
}

class _PageTipHostState extends State<PageTipHost> {
  void _dismiss(PageTip tip) =>
      setState(() => OnboardingPreferences.dismiss(tip.id));

  void _skipAll() =>
      setState(() => OnboardingPreferences.setTipsEnabled(enabled: false));

  @override
  Widget build(BuildContext context) {
    final tip = pageTipFor(widget.path);
    if (tip == null ||
        !OnboardingPreferences.tipsEnabled ||
        OnboardingPreferences.isDismissed(tip.id)) {
      return widget.child;
    }
    return Stack(
      children: [
        widget.child,
        StoreConnector<GlobalState, bool>(
          converter: (store) =>
              !store.state.isGameOver && tip.isRelevant(store.state),
          distinct: true,
          builder: (context, relevant) => relevant
              ? Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: _TipCard(
                      tip: tip,
                      onDismiss: () => _dismiss(tip),
                      onSkipAll: _skipAll,
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _TipCard extends StatelessWidget {
  const _TipCard({
    required this.tip,
    required this.onDismiss,
    required this.onSkipAll,
  });

  final PageTip tip;
  final VoidCallback onDismiss;
  final VoidCallback onSkipAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          margin: const EdgeInsets.all(12),
          elevation: 6,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.lightbulb_outline,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(tip.title, style: theme.textTheme.titleSmall),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(tip.text),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: onSkipAll,
                      child: const Text('Skip all tips'),
                    ),
                    TextButton(
                      onPressed: onDismiss,
                      child: const Text('Got it'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One step of the Getting started path, after Melvor's first tutorial
/// stages (woodcutting to combat) but with no skill locked behind it.
@immutable
class GettingStartedStep {
  const GettingStartedStep({
    required this.label,
    required this.route,
    required this.skill,
    required this.isDone,
  });

  final String label;

  /// The route name the step's Go button opens.
  final String route;

  /// The skill whose icon the step shows.
  final Skill skill;

  /// Whether the save shows the step done.
  final bool Function(GlobalState state) isDone;
}

GettingStartedStep _trainStep(String label, Skill skill) => GettingStartedStep(
  label: label,
  route: skill.routeName,
  skill: skill,
  isDone: (state) => !_untrained(state, skill),
);

/// The path, in order.
final List<GettingStartedStep> gettingStartedSteps = [
  _trainStep('Cut a Normal Tree', Skill.woodcutting),
  _trainStep('Burn some logs', Skill.firemaking),
  _trainStep('Catch a fish', Skill.fishing),
  _trainStep('Cook your catch', Skill.cooking),
  _trainStep('Mine copper or tin', Skill.mining),
  _trainStep('Smith a Bronze Bar', Skill.smithing),
  GettingStartedStep(
    label: 'Smith a weapon and equip it',
    route: Skill.smithing.routeName,
    skill: Skill.attack,
    isDone: (state) => state.equipment.gearInSlot(EquipmentSlot.weapon) != null,
  ),
  GettingStartedStep(
    label: 'Defeat a monster',
    route: Skill.attack.routeName,
    skill: Skill.hitpoints,
    isDone: (state) => !_neverKilled(state),
  ),
];

/// The first step of the path not yet done, with how many are done, or
/// null when all are.
({GettingStartedStep step, int done})? nextGettingStartedStep(
  GlobalState state,
) {
  final done = gettingStartedSteps.where((s) => s.isDone(state)).length;
  for (final step in gettingStartedSteps) {
    if (!step.isDone(state)) return (step: step, done: done);
  }
  return null;
}

/// The Getting started card: the path's next step, one tap from its
/// screen. Gone once every step is done, or once hidden.
class GettingStartedCard extends StatefulWidget {
  const GettingStartedCard({super.key});

  @override
  State<GettingStartedCard> createState() => _GettingStartedCardState();
}

class _GettingStartedCardState extends State<GettingStartedCard> {
  void _hide() => setState(OnboardingPreferences.hidePath);

  @override
  Widget build(BuildContext context) {
    if (!OnboardingPreferences.tipsEnabled ||
        OnboardingPreferences.pathHidden) {
      return const SizedBox.shrink();
    }
    return StoreConnector<GlobalState, ({GettingStartedStep step, int done})?>(
      converter: (store) => nextGettingStartedStep(store.state),
      distinct: true,
      builder: (context, next) {
        if (next == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final total = gettingStartedSteps.length;
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                dense: true,
                title: Text(
                  'Getting started',
                  style: theme.textTheme.titleSmall,
                ),
                subtitle: Text('${next.done} of $total done'),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Hide getting started',
                  onPressed: _hide,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LinearProgressIndicator(value: next.done / total),
              ),
              ListTile(
                leading: SkillImage(skill: next.step.skill, size: 28),
                title: Text(next.step.label),
                trailing: FilledButton.tonal(
                  onPressed: () => router.goNamed(next.step.route),
                  child: const Text('Go'),
                ),
                onTap: () => router.goNamed(next.step.route),
              ),
            ],
          ),
        );
      },
    );
  }
}
