import 'dart:async';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/pet_found_dialog.dart';
import 'package:ui/src/widgets/router.dart' show navigatorKey;
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_milestone_dialog.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/you_died_dialog.dart';

class ToastOverlay extends StatefulWidget {
  const ToastOverlay({required this.child, required this.service, super.key});

  final Widget child;
  final ToastService service;

  @override
  State<ToastOverlay> createState() => _ToastOverlayState();
}

class _ToastOverlayState extends State<ToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  Changes? _currentData;
  String? _errorMessage;
  Timer? _hideTimer;
  StreamSubscription<Changes>? _toastSubscription;
  StreamSubscription<String>? _errorSubscription;
  StreamSubscription<String>? _messageSubscription;
  StreamSubscription<Counts<MelvorId>>? _deathSubscription;
  StreamSubscription<MelvorId>? _petSubscription;
  StreamSubscription<Skill>? _skillMilestoneSubscription;
  StreamSubscription<Achievement>? _achievementSubscription;

  /// Achievements earned while the toast is up, newest last.
  final _achievements = <Achievement>[];

  /// Plain messages shown while the toast is up, without repeats.
  final _messages = <String>{};
  bool _isDeathDialogShowing = false;
  bool _isPetDialogShowing = false;
  final _petQueue = <MelvorId>[];
  bool _isSkillMilestoneDialogShowing = false;
  final _skillMilestoneQueue = <Skill>[];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);

    _toastSubscription = widget.service.toastStream.listen(_showToast);
    _errorSubscription = widget.service.errorStream.listen(_showError);
    _messageSubscription = widget.service.messageStream.listen(_showMessage);
    _deathSubscription = widget.service.deathStream.listen(_showDeathDialog);
    _petSubscription = widget.service.petUnlockedStream.listen(
      _showPetFoundDialog,
    );
    _skillMilestoneSubscription = widget.service.skillMilestoneStream.listen(
      _showSkillMilestoneDialog,
    );
    _achievementSubscription = widget.service.achievementStream.listen(
      _showAchievement,
    );
  }

  @override
  void dispose() {
    _toastSubscription?.cancel();
    _errorSubscription?.cancel();
    _messageSubscription?.cancel();
    _deathSubscription?.cancel();
    _petSubscription?.cancel();
    _skillMilestoneSubscription?.cancel();
    _achievementSubscription?.cancel();
    _controller.dispose();
    _hideTimer?.cancel();
    super.dispose();
  }

  void _showDeathDialog(Counts<MelvorId> lostOnDeath) {
    if (_isDeathDialogShowing) return;
    // ToastOverlay sits above the Navigator (in MaterialApp.builder),
    // so we must use navigatorKey to get a context below the Navigator.
    final navContext = navigatorKey.currentContext;
    if (navContext == null) return;
    _isDeathDialogShowing = true;

    showDialog<void>(
      context: navContext,
      builder: (context) => YouDiedDialog(
        lostOnDeath: lostOnDeath,
        registries: navContext.state.registries,
      ),
    ).then((_) {
      if (mounted) {
        _isDeathDialogShowing = false;
      }
    });
  }

  void _showPetFoundDialog(MelvorId petId) {
    _petQueue.add(petId);
    _showNextPetDialog();
  }

  void _showNextPetDialog() {
    if (_isPetDialogShowing || _petQueue.isEmpty) return;
    final navContext = navigatorKey.currentContext;
    if (navContext == null) return;
    _isPetDialogShowing = true;

    final petId = _petQueue.removeAt(0);
    final registries = navContext.state.registries;
    final pet = registries.pets.byId(petId);

    showDialog<void>(
      context: navContext,
      builder: (context) => PetFoundDialog(
        pet: pet,
        modifierMetadata: registries.modifierMetadata,
        numberMultiplier: navContext.state.numberMultiplier,
      ),
    ).then((_) {
      if (mounted) {
        _isPetDialogShowing = false;
        _showNextPetDialog();
      }
    });
  }

  void _showSkillMilestoneDialog(Skill skill) {
    _skillMilestoneQueue.add(skill);
    _showNextSkillMilestoneDialog();
  }

  void _showNextSkillMilestoneDialog() {
    if (_isSkillMilestoneDialogShowing || _skillMilestoneQueue.isEmpty) return;
    final navContext = navigatorKey.currentContext;
    if (navContext == null) return;
    _isSkillMilestoneDialogShowing = true;

    final skill = _skillMilestoneQueue.removeAt(0);

    showDialog<void>(
      context: navContext,
      builder: (context) => SkillMilestoneDialog(skill: skill),
    ).then((_) {
      if (mounted) {
        _isSkillMilestoneDialogShowing = false;
        _showNextSkillMilestoneDialog();
      }
    });
  }

  void _showToast(Changes data) {
    setState(() {
      final currentData = _currentData;
      if (currentData == null) {
        _currentData = data;
      } else {
        _currentData = currentData.merge(data);
      }
    });
    _resetHideTimer();
  }

  void _showAchievement(Achievement achievement) {
    setState(() => _achievements.add(achievement));
    _resetHideTimer();
  }

  void _showMessage(String message) {
    setState(() => _messages.add(message));
    _resetHideTimer();
  }

  void _showError(String message) {
    setState(() {
      _errorMessage = message;
    });
    _resetHideTimer();
  }

  void _resetHideTimer() {
    _controller.forward();
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 2), () {
      _controller.reverse().then((_) {
        if (mounted) {
          setState(() {
            _currentData = null;
            _errorMessage = null;
            _achievements.clear();
            _messages.clear();
          });
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentData = _currentData;
    final errorMessage = _errorMessage;
    final hasData = currentData != null && !currentData.isEmpty;
    final hasError = errorMessage != null;

    if (!hasData && !hasError && _achievements.isEmpty && _messages.isEmpty) {
      return widget.child;
    }

    final bubbles = <Widget>[
      for (final achievement in _achievements.take(_maxAchievementBubbles))
        _buildAchievementBubble(achievement.name),
      if (_achievements.length > _maxAchievementBubbles)
        _buildAchievementBubble(
          '${_achievements.length - _maxAchievementBubbles} more',
        ),
    ];

    // Add inventory change bubbles
    if (currentData != null) {
      if (DisplaySetting.itemNotifications.isOn) {
        final showHeld = DisplaySetting.itemQuantityInNotifications.isOn;
        final state = context.state;
        for (final entry in currentData.inventoryChanges.entries) {
          final item = state.registries.items.byId(entry.key);
          final held = showHeld ? state.inventory.countOfItem(item) : null;
          bubbles.add(_buildItemBubble(item, entry.value, held: held));
        }
      }

      if (DisplaySetting.xpNotifications.isOn) {
        for (final entry in currentData.skillXpChanges.entries) {
          bubbles.add(_buildSkillXpBubble(entry.key, entry.value));
        }
      }

      if (DisplaySetting.currencyNotifications.isOn) {
        for (final entry in currentData.currenciesGained.entries) {
          bubbles.add(_buildCurrencyBubble(entry.key, entry.value));
        }
      }

      // Veins located (gem veins, meteorites, starfalls), as Melvor's
      // MENU_TEXT_GEM_VEIN_LOCATED notification.
      for (final entry in currentData.veinHpFound.entries) {
        final rock = context.state.registries.mining.byId(entry.key);
        if (rock == null) continue;
        bubbles.add(
          _buildBubble('Vein located: ${rock.name} (+${entry.value} HP)'),
        );
      }

      // Ancient Relics found (Skill.rollForAncientRelics and level-up
      // unlocks notify in Melvor too).
      for (final relicId in currentData.relicsFound) {
        final relic = context.state.registries.ancientRelics.byId(relicId);
        bubbles.add(_buildBubble('Ancient Relic found: ${relic.name}'));
      }

      // Places discovered while exploring.
      for (final poiId in currentData.placesFound) {
        final poi = context.state.registries.cartography.poiById(poiId);
        if (poi != null) bubbles.add(_buildBubble('Discovered ${poi.name}'));
      }
    }

    bubbles.addAll(_messages.map(_buildBubble));

    // Add error bubble at the bottom
    if (errorMessage != null) {
      bubbles.add(_buildBubble(errorMessage, isError: true));
    }

    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 0,
          right: 0,
          bottom: 50,
          child: IgnorePointer(
            child: Center(
              child: FadeTransition(
                opacity: _opacity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: bubbles,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Achievements shown by name before the rest collapse into "N more".
  static const _maxAchievementBubbles = 3;

  Widget _buildAchievementBubble(String text) {
    return Material(
      color: Style.transparentColor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          color: Style.toastBackgroundDefault,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.emoji_events,
              size: 20,
              color: Style.achievementColor,
            ),
            const SizedBox(width: 8),
            Text(
              'Achievement: $text',
              style: const TextStyle(color: Style.textColorPrimary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBubble(String text, {bool isError = false}) {
    return Material(
      color: Style.transparentColor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          color: isError
              ? Style.toastBackgroundError
              : Style.toastBackgroundDefault,
        ),
        child: Text(
          text,
          style: const TextStyle(color: Style.textColorPrimary),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  /// A bubble for [count] of [item] gained or spent, with the bank total
  /// [held] after it when the player asks for it.
  Widget _buildItemBubble(Item item, int count, {int? held}) {
    return Material(
      color: Style.transparentColor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          color: Style.toastBackgroundDefault,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ItemImage(item: item, size: 20),
            const SizedBox(width: 8),
            Text(
              held == null
                  ? signedCountString(count)
                  : '${signedCountString(count)} '
                        '(${formatCount(held)})',
              style: const TextStyle(color: Style.textColorPrimary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSkillXpBubble(Skill skill, int xp) {
    return Material(
      color: Style.transparentColor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          color: Style.toastBackgroundDefault,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SkillImage(skill: skill, size: 20),
            const SizedBox(width: 8),
            Text(
              '${signedCountString(xp)} XP',
              style: const TextStyle(color: Style.textColorPrimary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrencyBubble(Currency currency, int amount) {
    return Material(
      color: Style.transparentColor,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(25),
          color: Style.toastBackgroundDefault,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CachedImage(assetPath: currency.assetPath, size: 20),
            const SizedBox(width: 8),
            Text(
              signedCountString(amount),
              style: const TextStyle(color: Style.textColorPrimary),
            ),
          ],
        ),
      ),
    );
  }
}
