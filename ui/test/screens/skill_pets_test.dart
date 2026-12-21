import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/pet_found_dialog.dart';

import '../helpers/ui_harness.dart';

/// A Random that always rolls the lowest value, so every chance hits: the
/// first completed action finds the skill's pet.
class _Lucky implements Random {
  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

const _beavis = MelvorId('melvorD:Beavis');

void main() {
  /// Cutting a Normal Tree since [start], with no pets found.
  GlobalState cutting(UiTester t, DateTime start) {
    final tree = t.registries.allActions.firstWhere(
      (a) => a.skill == Skill.woodcutting && a.name == 'Normal Tree',
    );
    return t.state().startAction(tree, random: Random(0)).copyWith(
      updatedAt: start,
    );
  }

  group('the pet found dialog', () {
    testScreen('shows when a live action finds a pet', (t) async {
      final start = DateTime.utc(2026);
      final store = await t.pumpRoute('/woodcutting', cutting(t, start));

      store.dispatchSync(
        UpdateActivityProgressAction(
          now: start.add(const Duration(seconds: 10)),
          random: _Lucky(),
        ),
      );
      expect(store.state.unlockedPets, contains(_beavis));
      await t.settle();
      expect(find.byType(PetFoundDialog), findsOneWidget);
      expect(find.text('Beavis'), findsOneWidget);
    });

    testScreen('follows the welcome-back dialog for a pet found offline', (
      t,
    ) async {
      final start = DateTime.timestamp().subtract(const Duration(minutes: 1));
      final store = await t.pumpRoute('/woodcutting', cutting(t, start));

      store.dispatchSync(ResumeFromPauseAction(random: _Lucky()));
      expect(store.state.unlockedPets, contains(_beavis));
      expect(store.state.timeAway?.changes.petsUnlocked, contains(_beavis));
      await t.settle();
      // The welcome-back dialog is up and lists the time away first.
      expect(find.byType(PetFoundDialog), findsNothing);

      store.dispatchSync(DismissWelcomeBackDialogAction());
      await t.settle();
      expect(find.byType(PetFoundDialog), findsOneWidget);
      expect(find.text('Beavis'), findsOneWidget);
    });

    testScreen('shows for a pet found by a farming harvest', (t) async {
      final store = await t.pumpRoute('/farming', t.state());
      // Harvesting runs outside the tick loop; any pet it finds still gets
      // its dialog.
      store.dispatchSync(_UnlockPet(_beavis));
      await t.settle();
      expect(find.byType(PetFoundDialog), findsOneWidget);
    });
  });
}

/// Unlocks [petId] directly, as paths outside the tick loop (a farming
/// harvest, an archaeology find, a shop purchase) do.
class _UnlockPet extends ReduxAction<GlobalState> {
  _UnlockPet(this.petId);
  final MelvorId petId;

  @override
  GlobalState reduce() =>
      state.copyWith(unlockedPets: {...state.unlockedPets, petId});
}
