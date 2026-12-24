import 'dart:async';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

/// The items, XP and currency just gained or spent, as one small strip that
/// shows briefly and takes no taps.
///
/// A running action gains the same things over and over, which would keep the
/// strip up for good. So what it gains shows the first time and then stays
/// quiet until it hasn't been gained for [quietPeriod]; a rare drop still
/// shows. What the player does by hand (a sale, a harvest) always shows.
class GainPopup extends StatefulWidget {
  const GainPopup({required this.service, super.key});

  final ToastService service;

  /// How long the strip stays up, however much more is gained meanwhile.
  static const showFor = Duration(milliseconds: 1500);

  /// How long a running action must go without a gain for it to show again.
  static const quietPeriod = Duration(seconds: 30);

  /// Kinds of gain shown before the rest collapse into "+N more".
  static const maxShown = 8;

  @override
  State<GainPopup> createState() => _GainPopupState();
}

class _GainPopupState extends State<GainPopup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _opacity = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final StreamSubscription<Changes> _playerSubscription;
  late final StreamSubscription<Changes> _actionSubscription;
  Timer? _hideTimer;

  /// Everything gained since the strip came up.
  Changes _gained = const Changes.empty();

  /// The items, skills and currencies on the strip.
  final _shown = <Object>{};

  /// What a running action gained lately, until its timer runs out.
  final _quiet = <Object, Timer>{};

  @override
  void initState() {
    super.initState();
    _playerSubscription = widget.service.toastStream.listen(
      (changes) => _show(changes, _kindsIn(changes)),
    );
    _actionSubscription = widget.service.actionGainStream.listen((changes) {
      final kinds = _kindsIn(changes);
      final fresh = kinds.difference(_quiet.keys.toSet());
      for (final kind in kinds) {
        _quiet[kind]?.cancel();
        _quiet[kind] = Timer(GainPopup.quietPeriod, () => _quiet.remove(kind));
      }
      _show(changes, fresh);
    });
  }

  @override
  void dispose() {
    _playerSubscription.cancel();
    _actionSubscription.cancel();
    _hideTimer?.cancel();
    for (final timer in _quiet.values) {
      timer.cancel();
    }
    _opacity.dispose();
    super.dispose();
  }

  /// The kinds of gain in [changes] that the player wants to see.
  static Set<Object> _kindsIn(Changes changes) => {
    if (DisplaySetting.itemNotifications.isOn)
      for (final entry in changes.inventoryChanges.entries) entry.key,
    if (DisplaySetting.xpNotifications.isOn)
      for (final entry in changes.skillXpChanges.entries) entry.key,
    if (DisplaySetting.currencyNotifications.isOn)
      ...changes.currenciesGained.keys,
  };

  /// Adds [changes] to the strip, along with the [fresh] kinds of gain.
  void _show(Changes changes, Set<Object> fresh) {
    if (fresh.isEmpty && _shown.isEmpty) return;
    setState(() {
      _gained = _gained.merge(changes);
      _shown.addAll(fresh);
    });
    if (fresh.isEmpty) return;
    _opacity.forward();
    _hideTimer?.cancel();
    _hideTimer = Timer(GainPopup.showFor, () async {
      await _opacity.reverse();
      // Something new may have brought the strip back while it faded.
      if (!mounted || !_opacity.isDismissed) return;
      setState(() {
        _gained = const Changes.empty();
        _shown.clear();
      });
    });
  }

  List<Widget> _gains(BuildContext context) {
    final state = context.state;
    final showHeld = DisplaySetting.itemQuantityInNotifications.isOn;
    String itemText(Item item, int count) {
      final change = signedCountString(count);
      if (!showHeld) return change;
      return '$change (${formatCount(state.inventory.countOfItem(item))})';
    }

    return [
      for (final MapEntry(key: id, value: count)
          in _gained.inventoryChanges.entries)
        if (_shown.contains(id))
          if (state.registries.items.byId(id) case final item)
            _Gain(
              image: ItemImage(item: item, size: _Gain.imageSize),
              text: itemText(item, count),
            ),
      for (final MapEntry(key: skill, value: xp)
          in _gained.skillXpChanges.entries)
        if (_shown.contains(skill))
          _Gain(
            image: SkillImage(skill: skill, size: _Gain.imageSize),
            text: '${signedCountString(xp)} XP',
          ),
      for (final MapEntry(key: currency, value: amount)
          in _gained.currenciesGained.entries)
        if (_shown.contains(currency))
          _Gain(
            image: CachedImage(
              assetPath: currency.assetPath,
              size: _Gain.imageSize,
            ),
            text: signedCountString(amount),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (_shown.isEmpty) return const SizedBox.shrink();
    final gains = _gains(context);
    final more = gains.length - GainPopup.maxShown;
    return IgnorePointer(
      child: FadeTransition(
        opacity: _opacity,
        child: Material(
          color: Style.toastBackgroundDefault,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Wrap(
              spacing: 10,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ...gains.take(GainPopup.maxShown),
                if (more > 0) Text('+$more more', style: _Gain.textStyle),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Gain extends StatelessWidget {
  const _Gain({required this.image, required this.text});

  final Widget image;
  final String text;

  static const double imageSize = 14;
  static const textStyle = TextStyle(
    color: Style.textColorPrimary,
    fontSize: 12,
  );

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        image,
        const SizedBox(width: 4),
        Text(text, style: textStyle),
      ],
    );
  }
}
