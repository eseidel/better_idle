import 'package:flutter/foundation.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/wide_layout.dart';

/// A statistics page that is not a skill.
///
/// Shares the selection preference with [Skill] (Combat is [Skill.combat]):
/// their names don't collide, so one key remembers either.
enum StatisticsOverview { general, golbinRaid }

/// A page of the Statistics screen: a [StatisticsOverview] or a [Skill]
/// (with [Skill.combat] for combat).
typedef StatisticsCategory = Enum;

/// [UiPreferences] key the selected category is remembered under.
const statisticsCategoryKey = 'statisticsCategory';

/// Every category, in the order the selector lists them.
final List<StatisticsCategory> statisticsCategories = [
  StatisticsOverview.general,
  Skill.combat,
  StatisticsOverview.golbinRaid,
  ...Skill.values.where((s) => s != Skill.combat),
];

/// The [statisticsCategories] that exist in a game with [registries]: an
/// expansion's skills only when it is enabled.
List<StatisticsCategory> statisticsCategoriesFor(Registries registries) => [
  for (final category in statisticsCategories)
    if (category is! Skill || registries.hasSkill(category)) category,
];

/// A labelled value on the Statistics screen.
@immutable
class StatLine {
  const StatLine(this.label, this.value);

  final String label;
  final String value;

  @override
  bool operator ==(Object other) =>
      other is StatLine && other.label == label && other.value == value;

  @override
  int get hashCode => Object.hash(label, value);
}

/// The lines for one category, compared by value so the page rebuilds only
/// when a shown number changes rather than on every tick.
@immutable
class _StatLines {
  const _StatLines(this.lines);

  final List<StatLine> lines;

  @override
  bool operator ==(Object other) =>
      other is _StatLines && listEquals(other.lines, lines);

  @override
  int get hashCode => Object.hashAll(lines);
}

String _count(int value) => preciseNumberString(value);

String _time(int ticks) => compactDurationFromTicks(ticks);

/// The lines shown for [category] in [state].
List<StatLine> statLinesFor(GlobalState state, StatisticsCategory category) {
  if (category == StatisticsOverview.general) return _generalLines(state);
  if (category == StatisticsOverview.golbinRaid) return _raidLines(state);
  final skill = category as Skill;
  if (skill == Skill.combat) return _combatLines(state);
  return _skillLines(state, skill);
}

List<StatLine> _generalLines(GlobalState state) {
  final stats = state.statistics;
  var totalXp = 0.0;
  for (final skill in state.registries.skills) {
    totalXp += state.skillState(skill).xp;
  }
  var masteryLevel = 0;
  var masteryXp = 0.0;
  for (final actionState in state.actionStates.values) {
    masteryLevel += actionState.masteryLevel;
    masteryXp += actionState.masteryXp;
  }
  var ticksSpent = 0;
  for (final counts in stats.skills.values) {
    ticksSpent += counts[SkillStat.ticksSpent] ?? 0;
  }
  int general(GeneralStat stat) => stats.generalStat(stat);
  return [
    StatLine('Total XP', _count(totalXp.floor())),
    StatLine('Total mastery level', _count(masteryLevel)),
    StatLine('Total mastery XP', _count(masteryXp.floor())),
    StatLine('Time spent on actions', _time(ticksSpent)),
    StatLine('GP earned', _count(general(GeneralStat.gpEarned))),
    StatLine('Items sold', _count(general(GeneralStat.itemsSold))),
    StatLine('GP from sales', _count(general(GeneralStat.gpFromSales))),
    StatLine('Shop purchases', _count(general(GeneralStat.shopPurchases))),
    StatLine('GP spent in shop', _count(general(GeneralStat.gpSpentInShop))),
    StatLine('GP spent in all', _count(general(GeneralStat.gpSpent))),
  ];
}

List<StatLine> _combatLines(GlobalState state) {
  final stats = state.statistics;
  int general(GeneralStat stat) => stats.generalStat(stat);
  final hits = general(GeneralStat.attacksHit);
  final misses = general(GeneralStat.attacksMissed);
  final attacks = hits + misses;
  return [
    StatLine('Monsters killed', _count(stats.totalMonsterKills)),
    StatLine('Deaths', _count(general(GeneralStat.deaths))),
    StatLine(
      'Time fighting',
      _time(stats.skillStat(Skill.combat, SkillStat.ticksSpent)),
    ),
    StatLine('Damage dealt', _count(general(GeneralStat.damageDealt))),
    StatLine('Damage taken', _count(general(GeneralStat.damageTaken))),
    StatLine('Attacks hit', _count(hits)),
    StatLine('Attacks missed', _count(misses)),
    StatLine(
      'Accuracy',
      attacks == 0 ? '-' : '${(100 * hits / attacks).toStringAsFixed(1)}%',
    ),
    StatLine('Food eaten', _count(general(GeneralStat.foodEaten))),
    StatLine('HP from food', _count(general(GeneralStat.hpFromFood))),
  ];
}

/// The lifetime lines for one monster (Melvor's completion-log monster
/// stats, `MonsterStats` in statistics.js).
List<StatLine> monsterStatLines(Statistics stats, MelvorId monsterId) {
  int stat(MonsterStat s) => stats.monsterStat(monsterId, s);
  return [
    StatLine('Killed', _count(stats.monsterKillCount(monsterId))),
    StatLine('Killed you', _count(stats.killedByCount(monsterId))),
    StatLine('Seen', _count(stat(MonsterStat.seen))),
    StatLine('Ran away', _count(stat(MonsterStat.ranAway))),
    StatLine('Damage dealt', _count(stat(MonsterStat.damageDealt))),
    StatLine('Damage taken', _count(stat(MonsterStat.damageTaken))),
    StatLine('Your hits', _count(stat(MonsterStat.playerHits))),
    StatLine('Your misses', _count(stat(MonsterStat.playerMisses))),
    StatLine('Its hits', _count(stat(MonsterStat.monsterHits))),
    StatLine('Its misses', _count(stat(MonsterStat.monsterMisses))),
  ];
}

List<StatLine> _raidLines(GlobalState state) {
  int raid(RaidStat stat) => state.statistics.raidStat(stat);
  return [
    StatLine('Golbins killed', _count(raid(RaidStat.golbinsKilled))),
    StatLine('Waves completed', _count(raid(RaidStat.wavesCompleted))),
    StatLine('Most waves in a raid', _count(raid(RaidStat.mostWavesCompleted))),
    StatLine('Deaths', _count(raid(RaidStat.deaths))),
    StatLine('Raid Coins earned', _count(raid(RaidStat.raidCoinsEarned))),
    StatLine('Time raiding', _time(raid(RaidStat.ticksSpent))),
    StatLine('Longest raid', _time(raid(RaidStat.longestRaidTicks))),
  ];
}

/// General counters that belong on [skill]'s page.
List<(String, GeneralStat)> _skillGeneralStats(Skill skill) => switch (skill) {
  Skill.slayer => const [
    ('Slayer Coins earned', GeneralStat.slayerCoinsEarned),
    ('Monsters killed on task', GeneralStat.slayerTaskKills),
  ],
  Skill.prayer => const [
    ('Prayer points earned', GeneralStat.prayerPointsEarned),
    ('Prayer points spent', GeneralStat.prayerPointsSpent),
  ],
  Skill.summoning => const [('Tablets used', GeneralStat.summoningTabletsUsed)],
  Skill.agility => const [
    ('Courses completed', GeneralStat.agilityCoursesCompleted),
  ],
  Skill.cartography => const [
    ('Map refinements bought', GeneralStat.mapRefinementsPurchased),
  ],
  Skill.farming => const [
    ('Seeds planted', GeneralStat.seedsPlanted),
    ('Compost used', GeneralStat.compostUsed),
    ('Weird Gloop used', GeneralStat.gloopUsed),
    ('Crops died', GeneralStat.cropsDied),
    ('Allotments harvested', GeneralStat.allotmentsHarvested),
    ('Herbs harvested', GeneralStat.herbsHarvested),
    ('Trees harvested', GeneralStat.treesHarvested),
    ('Food gained', GeneralStat.farmingFoodGained),
    ('Herbs gained', GeneralStat.herbsGained),
    ('Logs gained', GeneralStat.logsGained),
    ('Time waiting for crops', GeneralStat.ticksWaitingForCrops),
    ('Time waiting for dead crops', GeneralStat.ticksWaitingForDeadCrops),
  ],
  _ => const [],
};

/// General counters that hold ticks, shown as durations.
const Set<GeneralStat> _tickStats = {
  GeneralStat.ticksWaitingForCrops,
  GeneralStat.ticksWaitingForDeadCrops,
};

String _generalValue(Statistics stats, GeneralStat stat) {
  final value = stats.generalStat(stat);
  return _tickStats.contains(stat) ? _time(value) : _count(value);
}

/// What [skill]'s passive actions and passive time are called, or null if
/// it has none.
(String, String)? _passiveLabels(Skill skill) => switch (skill) {
  Skill.cooking => ('Passive cooks', 'Passive cooking time'),
  Skill.firemaking => ('Bonfires lit', 'Bonfire time'),
  _ => null,
};

/// What a failed action is called in [skill], or null if it can't fail.
String? _failureLabel(Skill skill) => switch (skill) {
  Skill.cooking => 'Food burnt',
  Skill.thieving => 'Failed pickpockets',
  _ => null,
};

List<StatLine> _skillLines(GlobalState state, Skill skill) {
  final stats = state.statistics;
  final skillState = state.skillState(skill);
  int stat(SkillStat s) => stats.skillStat(skill, s);
  final failureLabel = _failureLabel(skill);
  final passive = _passiveLabels(skill);
  final gpLabel = skill == Skill.thieving ? 'GP stolen' : 'GP earned';
  return [
    StatLine('Level', _count(skillState.skillLevel)),
    StatLine('XP', _count(skillState.xp.floor())),
    StatLine('Actions', _count(stat(SkillStat.actions))),
    StatLine('Time spent', _time(stat(SkillStat.ticksSpent))),
    StatLine('Items gained', _count(stat(SkillStat.itemsGained))),
    if (skill.isConsuming) ...[
      StatLine('Items used', _count(stat(SkillStat.itemsUsed))),
      StatLine('Items preserved', _count(stat(SkillStat.itemsPreserved))),
    ],
    if (failureLabel != null)
      StatLine(failureLabel, _count(stat(SkillStat.failures))),
    if (passive case (final actions, final time)) ...[
      StatLine(actions, _count(stat(SkillStat.passiveActions))),
      StatLine(time, _time(stat(SkillStat.passiveTicks))),
    ],
    if (skill == Skill.thieving || stat(SkillStat.gpEarned) > 0)
      StatLine(gpLabel, _count(stat(SkillStat.gpEarned))),
    if (skill == Skill.mining || skill == Skill.astrology) ...[
      StatLine('Veins located', _count(stat(SkillStat.veinsFound))),
      StatLine('Vein HP located', _count(stat(SkillStat.veinHpFound))),
    ],
    for (final (label, general) in _skillGeneralStats(skill))
      StatLine(label, _generalValue(stats, general)),
  ];
}

String _categoryLabel(StatisticsCategory category) => switch (category) {
  StatisticsOverview.general => 'General',
  StatisticsOverview.golbinRaid => 'Golbin Raid',
  final Skill skill => skill.name,
  _ => category.name,
};

/// Lifetime statistics, General and Combat first and then one page per
/// skill. The selected page is remembered across visits and restarts.
class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  StatisticsCategory _selected =
      uiPreferences.getEnum(statisticsCategoryKey, statisticsCategories) ??
      StatisticsOverview.general;

  void _select(StatisticsCategory category) {
    uiPreferences.setEnum(statisticsCategoryKey, category);
    setState(() => _selected = category);
  }

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      title: const Text('Statistics'),
      body: Column(
        children: [
          _CategorySelector(selected: _selected, onSelected: _select),
          const Divider(height: 1),
          Expanded(
            child: StoreConnector<GlobalState, _StatLines>(
              converter: (store) =>
                  _StatLines(statLinesFor(store.state, _selected)),
              distinct: true,
              builder: (context, viewModel) => RememberedScroll(
                preferenceKey: 'statisticsScroll.${_selected.name}',
                builder: (context, controller) => ListView(
                  controller: controller,
                  children: [
                    _SectionHeader(title: _categoryLabel(_selected)),
                    TileColumns(
                      children: [
                        for (final line in viewModel.lines)
                          _StatRow(label: line.label, value: line.value),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategorySelector extends StatefulWidget {
  const _CategorySelector({required this.selected, required this.onSelected});

  final StatisticsCategory selected;
  final ValueChanged<StatisticsCategory> onSelected;

  @override
  State<_CategorySelector> createState() => _CategorySelectorState();
}

class _CategorySelectorState extends State<_CategorySelector> {
  final GlobalKey _selectedKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Bring a remembered selection far down the list into view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _selectedKey.currentContext;
      if (context != null && context.mounted) {
        Scrollable.ensureVisible(context, alignment: 0.5);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          for (final category in statisticsCategoriesFor(
            context.state.registries,
          ))
            Padding(
              key: category == widget.selected ? _selectedKey : null,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                avatar: category is Skill
                    ? SkillImage(skill: category, size: 20)
                    : Icon(switch (category) {
                        StatisticsOverview.golbinRaid => Icons.groups,
                        _ => Icons.bar_chart,
                      }, size: 20),
                label: Text(_categoryLabel(category)),
                selected: category == widget.selected,
                onSelected: (_) => widget.onSelected(category),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: Style.categoryHeaderColor,
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}
