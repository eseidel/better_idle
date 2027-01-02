import 'dart:async';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/raid_actions.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/currency_display.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/hp_bar.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/prayer_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/wide_layout.dart';

/// Golbin Raid: a wave-based mini-game with its own player.
///
/// The raid runs only while this page is open and the app is in the
/// foreground; leaving pauses it, and offline time never advances it.
class GolbinRaidPage extends StatefulWidget {
  const GolbinRaidPage({super.key});

  @override
  State<GolbinRaidPage> createState() => _GolbinRaidPageState();
}

class _GolbinRaidPageState extends State<GolbinRaidPage>
    with WidgetsBindingObserver {
  static const _interval = Duration(milliseconds: 200);

  Timer? _timer;
  final Stopwatch _clock = Stopwatch();
  bool _paused = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock.start();
    _timer = Timer.periodic(_interval, (_) => _tick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _clock.reset();
  }

  void _tick() {
    final elapsed = _clock.elapsed;
    final ticks = ticksFromDuration(elapsed);
    if (ticks <= 0) return;
    _clock.reset();
    final run = context.state.golbinRaid.run;
    if (run == null || run.isChoosing || _paused || !_foreground) return;
    // A stalled frame shouldn't fast-forward a fight.
    context.dispatch(AdvanceRaidAction(ticks.clamp(1, 10)));
  }

  @override
  Widget build(BuildContext context) {
    final run = context.state.golbinRaid.run;
    return GameScaffold(
      title: const Text('Golbin Raid'),
      body: run == null
          ? const _RaidLobby()
          : _RaidRunView(
              run: run,
              paused: _paused,
              onTogglePause: () => setState(() => _paused = !_paused),
            ),
    );
  }
}

// --- Lobby ---

class _RaidLobby extends StatelessWidget {
  const _RaidLobby();

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final raid = state.golbinRaid;
    final difficulty = raid.selectedDifficulty;
    final mostWaves = state.statistics.raidStat(RaidStat.mostWavesCompleted);
    return RememberedScroll(
      preferenceKey: 'golbinRaidLobbyScroll',
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CurrencyDisplay(
                        currency: Currency.raidCoins,
                        amount: state.currency(Currency.raidCoins),
                      ),
                      const Spacer(),
                      Text('Most waves: $mostWaves'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<RaidDifficulty>(
                    segments: [
                      for (final d in RaidDifficulty.values)
                        ButtonSegment(value: d, label: Text(d.displayName)),
                    ],
                    selected: {difficulty},
                    onSelectionChanged: (selected) => context.dispatch(
                      SelectRaidDifficultyAction(selected.single),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _difficultySummary(difficulty),
                    style: const TextStyle(color: Style.textColorSecondary),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Start raid'),
                    onPressed: () => context.dispatch(StartRaidAction()),
                  ),
                ],
              ),
            ),
          ),
          const _RaidShop(),
          if (raid.history.isNotEmpty) _RaidHistory(history: raid.history),
        ],
      ),
    );
  }

  static String _difficultySummary(RaidDifficulty d) {
    final parts = <String>[
      '${d.coinMultiplier}x Raid Coins',
      if (d.enemyHpPercent != 0) 'golbin HP ${_signed(d.enemyHpPercent)}%',
      if (d.enemyAccuracyPercent != 0) _scaling(d),
      if (d.hasModifierPicks) _picks(d),
    ];
    return parts.join(' · ');
  }

  static String _scaling(RaidDifficulty d) =>
      'golbin accuracy, max hit and evasion '
      '${_signed(d.enemyAccuracyPercent)}%';

  static String _picks(RaidDifficulty d) =>
      '${d.positiveModifierCount} positive and '
      '${d.negativeModifierCount} negative modifier picks every 10 waves';

  static String _signed(int value) => value > 0 ? '+$value' : '$value';
}

class _RaidShop extends StatelessWidget {
  const _RaidShop();

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final shop = state.registries.shop;
    final purchases = [
      for (final purchase in shop.all)
        if (shop.isGolbinRaidPurchase(purchase)) purchase,
    ];
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Text(
              'Raid shop',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          TileColumns(
            children: [
              for (final purchase in purchases)
                _RaidShopRow(purchase: purchase),
            ],
          ),
        ],
      ),
    );
  }
}

class _RaidShopRow extends StatelessWidget {
  const _RaidShopRow({required this.purchase});

  final ShopPurchase purchase;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final remaining = state.shopPurchasesRemaining(purchase);
    final soldOut = remaining == 0;
    final cost = state.resolveShopCost(purchase);
    final owned = state.shop.purchaseCount(purchase.id);
    return ListTile(
      dense: true,
      title: Text(purchase.name),
      subtitle: Text(
        [?purchase.description, if (owned > 0) 'Owned: $owned'].join('\n'),
      ),
      trailing: soldOut
          ? const Text('Sold out')
          : FilledButton(
              onPressed: cost.canAfford ? () => _buy(context) : null,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (currency, amount) in cost.currencyCosts)
                    CurrencyDisplay(currency: currency, amount: amount),
                ],
              ),
            ),
    );
  }

  Future<void> _buy(BuildContext context) async {
    if (!purchase.contains.lootBox) {
      context.dispatch(PurchaseShopItemAction(purchaseId: purchase.id));
      return;
    }
    final action = OpenGolbinCrateAction();
    final messenger = ScaffoldMessenger.of(context);
    await context.dispatchAndWait(action);
    final item = action.unlocked;
    if (item != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('Unlocked ${item.name} for raid offers')),
      );
    }
  }
}

class _RaidHistory extends StatelessWidget {
  const _RaidHistory({required this.history});

  final List<RaidHistoryEntry> history;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Text(
              'Recent raids',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          for (final entry in history.reversed)
            ListTile(
              dense: true,
              leading: Icon(
                entry.died ? Icons.dangerous : Icons.directions_run,
              ),
              title: Text(
                '${entry.difficulty.displayName}: '
                '${entry.wavesCompleted} waves, ${entry.kills} kills',
              ),
              trailing: CurrencyDisplay(
                currency: Currency.raidCoins,
                amount: entry.coinsEarned,
              ),
            ),
        ],
      ),
    );
  }
}

// --- A raid in progress ---

class _RaidRunView extends StatelessWidget {
  const _RaidRunView({
    required this.run,
    required this.paused,
    required this.onTogglePause,
  });

  final RaidRun run;
  final bool paused;
  final VoidCallback onTogglePause;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final phase = run.phase;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _RaidStatus(run: run),
              const SizedBox(height: 8),
              _PlayerPanel(run: run),
              const SizedBox(height: 8),
              switch (phase) {
                RaidChoosingModifier() => _ModifierChoice(phase: phase),
                RaidChoosingCategory() => const _CategoryChoice(),
                RaidChoosingItem() => _ItemChoice(phase: phase),
                RaidFighting() => _GolbinPanel(run: run, fight: phase),
                RaidSpawning() => const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('A golbin approaches...'),
                  ),
                ),
              },
              if (state.raidPrayerUnlocked) ...[
                const SizedBox(height: 8),
                PrayerPanel(
                  prayers: run.player.prayer,
                  level: state.raidPrayerLevel,
                  blocker: state.raidPrayerBlocker,
                  onToggle: (prayer) =>
                      context.dispatch(ToggleRaidPrayerAction(prayer)),
                  onAllOff: () =>
                      context.dispatch(DeactivateRaidPrayersAction()),
                  onRestore: () => context.dispatch(RestoreRaidPrayersAction()),
                ),
              ],
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                    label: Text(paused ? 'Resume' : 'Pause'),
                    onPressed: onTogglePause,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SkipWaveButton(run: run, state: state),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.directions_run),
                    label: const Text('Flee'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Style.errorColor,
                    ),
                    onPressed: () => _confirmFlee(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmFlee(BuildContext context) async {
    final coins = RaidRules.coinsEarned(run.wave, run.difficulty);
    final flee = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Flee the raid?'),
        content: Text('You will leave with $coins Raid Coins.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Flee'),
          ),
        ],
      ),
    );
    if ((flee ?? false) && context.mounted) {
      context.dispatch(FleeRaidAction());
    }
  }
}

class _SkipWaveButton extends StatelessWidget {
  const _SkipWaveButton({required this.run, required this.state});

  final RaidRun run;
  final GlobalState state;

  @override
  Widget build(BuildContext context) {
    final cost = state.raidWaveSkipCost;
    final canSkip =
        !run.isChoosing && state.currency(Currency.raidCoins) >= cost;
    return OutlinedButton(
      onPressed: canSkip ? () => context.dispatch(SkipRaidWaveAction()) : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Skip '),
          CurrencyDisplay(currency: Currency.raidCoins, amount: cost),
        ],
      ),
    );
  }
}

class _RaidStatus extends StatelessWidget {
  const _RaidStatus({required this.run});

  final RaidRun run;

  @override
  Widget build(BuildContext context) {
    final coins = RaidRules.coinsEarned(run.wave, run.difficulty);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Text(
              'Wave ${run.wave + 1}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 8),
            Text(
              '${run.waveProgress}/${run.waveLength}',
              style: const TextStyle(color: Style.textColorSecondary),
            ),
            const Spacer(),
            Text('${run.kills} kills  '),
            CurrencyDisplay(currency: Currency.raidCoins, amount: coins),
          ],
        ),
      ),
    );
  }
}

class _PlayerPanel extends StatelessWidget {
  const _PlayerPanel({required this.run});

  final RaidRun run;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final player = run.player;
    final weapon = player.weapon;
    final ammo = player.gear[EquipmentSlot.quiver];
    final food = player.food;
    final runeCount = player.runes.values.fold(0, (a, b) => a + b);
    final hp = state.raidPlayerHp(run);
    final maxHp = state.raidPlayerMaxHp(run);
    final attackStyle = state.raidAttackStyle(run);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('You  $hp / $maxHp HP'),
            const SizedBox(height: 4),
            HpBar(currentHp: hp, maxHp: maxHp),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (weapon != null) _Kit(item: weapon, label: weapon.name),
                if (ammo != null)
                  _Kit(item: ammo, label: '${player.quiverCount}'),
                if (food != null) _Kit(item: food.item, label: '${food.count}'),
                if (runeCount > 0) Text('$runeCount runes'),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final style in player.combatType.attackStyles)
                  ChoiceChip(
                    label: Text(style.name),
                    selected: style == attackStyle,
                    onSelected: (_) =>
                        context.dispatch(SetRaidAttackStyleAction(style)),
                  ),
              ],
            ),
            if (player.combatType == CombatType.magic) ...[
              const SizedBox(height: 8),
              _RaidSpellPicker(run: run),
            ],
          ],
        ),
      ),
    );
  }
}

/// One tap picks the spell the raid player casts. Lists the spells its
/// magic level allows; the one being cast is selected, and spells the held
/// runes can't pay for are dimmed. The pick carries over to later raids.
class _RaidSpellPicker extends StatelessWidget {
  const _RaidSpellPicker({required this.run});

  final RaidRun run;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final casting = state.raidAttackSpell(run);
    final spells = state.raidCastableSpells(run);
    if (spells.isEmpty) return const Text('No spells castable yet');
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final spell in spells)
          ChoiceChip(
            avatar: CachedImage(assetPath: spell.media, size: 20),
            label: Text(
              spell.name,
              style: state.raidCanAffordSpell(run, spell)
                  ? null
                  : const TextStyle(color: Style.textColorSecondary),
            ),
            selected: spell == casting,
            onSelected: (_) =>
                context.dispatch(SetRaidAttackSpellAction(spell)),
          ),
      ],
    );
  }
}

class _Kit extends StatelessWidget {
  const _Kit({required this.item, required this.label});

  final Item item;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ItemImage(item: item, size: 24),
        const SizedBox(width: 4),
        Text(label),
      ],
    );
  }
}

class _GolbinPanel extends StatelessWidget {
  const _GolbinPanel({required this.run, required this.fight});

  final RaidRun run;
  final RaidFighting fight;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final golbin = fight.golbin;
    final maxHp = state.golbinMaxHp(run, golbin);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    golbin.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (golbin.isBoss)
                  const Chip(
                    label: Text('Boss'),
                    visualDensity: VisualDensity.compact,
                  ),
                const SizedBox(width: 4),
                Text(golbin.attackType.name),
              ],
            ),
            const SizedBox(height: 4),
            HpBar(
              currentHp: fight.golbinHp,
              maxHp: maxHp,
              color: Style.monsterHpBarColor,
            ),
            for (final id in golbin.passiveIds)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  state.registries.combatEffects.passive(id).name,
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// --- Choices: one tap each ---

class _ModifierChoice extends StatelessWidget {
  const _ModifierChoice({required this.phase});

  final RaidChoosingModifier phase;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final metadata = state.registries.modifierMetadata;
    String describe(RaidModifierOffer offer) => metadata.formatDescription(
      name: offer.modifier.name,
      value: offer.modifier.value,
      numberMultiplier: state.numberMultiplier,
    );
    final positive = phase.isPositive;
    return _ChoiceCard(
      title: positive ? 'Pick a blessing' : 'Pick a curse',
      children: [
        for (final (index, offer) in phase.offers.indexed)
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: positive ? Style.successColor : Style.errorColor,
              padding: const EdgeInsets.all(12),
            ),
            onPressed: () => context.dispatch(PickRaidModifierAction(index)),
            child: Text(
              '${offer.toGolbins ? 'Golbins' : 'You'}: ${describe(offer)}',
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

class _CategoryChoice extends StatelessWidget {
  const _CategoryChoice();

  static const Map<RaidItemCategory, (String, IconData)> _labels = {
    RaidItemCategory.weapons: ('Weapons', Icons.gavel),
    RaidItemCategory.armour: ('Armour', Icons.shield),
    RaidItemCategory.ammo: ('Ammo', Icons.arrow_upward),
    RaidItemCategory.runes: ('Runes', Icons.auto_awesome),
    RaidItemCategory.food: ('Food', Icons.restaurant),
    RaidItemCategory.passives: ('Reroll passive', Icons.autorenew),
  };

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final level =
        GolbinRaidRegistry.itemLevelBrackets[RaidRules.waveBracket(
          state.golbinRaid.run!.wave,
        )] -
        1;
    return _ChoiceCard(
      title: 'Wave cleared: choose a reward',
      subtitle: 'Items up to level $level',
      children: [
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.4,
          children: [
            for (final category in state.raidCategories())
              OutlinedButton(
                onPressed: () =>
                    context.dispatch(ChooseRaidCategoryAction(category)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_labels[category]!.$2),
                    Text(_labels[category]!.$1, textAlign: TextAlign.center),
                  ],
                ),
              ),
          ],
        ),
        TextButton(
          onPressed: () => context.dispatch(SkipRaidOfferAction()),
          child: const Text('Take nothing'),
        ),
      ],
    );
  }
}

class _ItemChoice extends StatelessWidget {
  const _ItemChoice({required this.phase});

  final RaidChoosingItem phase;

  @override
  Widget build(BuildContext context) {
    final topUp = phase.topUp;
    final registry = context.state.registries.combatEffects;
    String specialNames(RaidItemOffer offer) => [
      for (final id in offer.altAttackIds) registry.attack(id).name,
    ].join(', ');
    return _ChoiceCard(
      title: 'Choose one',
      children: [
        for (final (index, offer) in phase.offers.indexed)
          Card(
            key: ValueKey('raid-offer-$index'),
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: ItemImage(item: offer.item),
              title: Text(offer.item.name),
              // An alt offer attacks with random specials, not its own.
              subtitle: offer.isAlt
                  ? Text('Special: ${specialNames(offer)}')
                  : null,
              trailing: offer.quantity > 1 ? Text('x${offer.quantity}') : null,
              onTap: () => context.dispatch(TakeRaidOfferAction(index)),
            ),
          ),
        if (topUp != null)
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.add),
              title: Text(
                phase.category == RaidItemCategory.runes
                    ? '+$topUp of every rune held'
                    : '+$topUp of equipped ammo',
              ),
              onTap: () => context.dispatch(TakeRaidOfferAction(null)),
            ),
          ),
        TextButton(
          onPressed: () => context.dispatch(SkipRaidOfferAction()),
          child: const Text('Take nothing'),
        ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: const TextStyle(color: Style.textColorSecondary),
              ),
            const SizedBox(height: 8),
            for (final child in children)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: child),
          ],
        ),
      ),
    );
  }
}
