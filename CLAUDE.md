Inspired by Melvor Idle, built with Flutter for mobile. Two packages:

- **logic/** - Pure Dart game logic, no Flutter dependencies.
- **ui/** - Flutter app with async_redux state management.

## Commands

- `dart test -r failures-only` - run tests (from logic/)
- `tool/test_logic.sh` - run all of logic's tests in about half the time
- `flutter test -r failures-only` - run tests (from ui/)
- `dart run tool/warm_cache.dart` - pre-fetch Melvor data into .cache (from
  logic/). Tests read the cache and never populate it, so a cold cache fails
  every run. From ui/ use `dart run ../logic/tool/warm_cache.dart .cache`
- `dart run tool/coverage.dart` - run tests with coverage summary (from logic/)
- `dart run tool/coverage.dart --check` - same, fails if below 90%
- `dart run bin/solver.dart` - run the A* solver CLI (from logic/)
- `node tool/combat_crosscheck.mjs` - regenerate test/combat_crosscheck/expected.json
  by running Melvor's own combat stat code (from logic/; reads the web archive
  at ~/Code/personal/melvor_data/web_archive, or the path given)
- `node tool/skill_crosscheck.mjs` - the same for skill formulas, writing
  test/skill_crosscheck/expected.json
- `dart format .` and `dart fix --apply .` - run from repo root
- `dart analyze --fatal-infos` - the bar for new code. CI currently enforces
  only `--fatal-warnings`; `logic` carries 45 pre-existing infos (see #283)
- `npx cspell` - spell check, must pass
- `tool/new_worktree.sh <branch>` - a worktree ready to work in, off the latest
  main, in `.claude/worktrees/`
- `tool/land.sh <pr>...` - merge PRs when CI passes, wait for the web deploy,
  and remove their worktrees and branches
- `gh workflow run ios.yml -f release=true` - make a new TestFlight build. Merges
  to main ship to the iPhone app by themselves: a Shorebird patch, or a
  TestFlight build when native code changed (`tool/ship_ios.sh`)
- `node tool/screenshot/screenshot.mjs --save save.json /farming "tap:Spend XP"
  shot` - drive the web build with a save, take screenshots, and time how long
  each step freezes the page (from ui/; setup is in the file's header).
  `dart run tool/late_game_save.dart` (from logic/) prints a save to use

## Gotchas

- **Every workflow tracks Flutter `stable`.** Nothing is pinned, so a Flutter
  release can turn CI red with no code change - a new lint is the usual cause.
  Check which version CI used before concluding the failure is yours.
- **`ui/pubspec.lock` is checked in** (it is an app, not a library) so a newer
  SDK re-resolving it is a real change to commit, not noise.
- **`.github/workflows/shorebird_ci.yaml` is generated** by `shorebird_ci
  generate`, which drops the hand-added steps: the two cache-warming steps
  and the `test_with_coverage` test run (#642). They are marked with
  comments; re-add them after regenerating.

## Design Goals

- **Better than Melvor, not a port.** Melvor Idle's code quality is poor. Its
  JS source is a reference for what the game does (formulas, rules, what the
  data means), never for how to structure code here. Write idiomatic,
  well-typed Dart.
- **Fix Melvor's frustrations.** Remember the player's choices (selections,
  filters, last recipe, tab, scroll position), make common actions one tap,
  and keep screens fast.
- **The simulator must be fast.** Offline progress and the solver play far
  forward. Avoid per-tick allocation and recomputation in hot paths, and
  measure before and after changing the tick loop.
- **Fix design mistakes rather than work around them.** Do it in a focused
  refactor first (e.g. `logic/doc/action_capabilities.md`).

## Key Architecture

- **GlobalState** (logic/lib/src/state.dart) - immutable state, JSON-serializable
- **Tick System** (logic/lib/src/tick.dart, consume_ticks.dart) - 100ms ticks, `consumeTicks()` processes actions
- **Registries** (logic/lib/src/data/registries.dart) - central access to all game data
- **MelvorId** - strongly-typed IDs (e.g., `melvorD:Oak_Tree`), data cached in `.cache/assets/`
- **Solver** (logic/lib/src/solver/) - A* path-finding for automated goal-seeking

## Remembering UI state

Players' choices must survive leaving a screen and restarting the app. Never
keep one in a widget's `State` field. Pick the home by what the choice is:

- **Tied to the save** (selected recipe or action, bank tab, equipped spell,
  potion): `GlobalState`. Skill screens use `GlobalState.selectedSkillActions`
  through `SetSelectedSkillAction` and `resolveSelectedAction`
  (`ui/lib/src/widgets/selected_action.dart`).
- **Presentation only** (filters, sort modes, quantities, open tab):
  `UiPreferences` (`ui/lib/src/services/ui_preferences.dart`), a device-wide
  store outside the save slots. Read the saved value when the `State` is
  created (`uiPreferences.getEnum` / `getBool` / `getInt`, with a default) and
  write it in the change handler. Give each key a `static const preferenceKey`
  next to its enum. Tabs: `createRememberedTabController`
  (`ui/lib/src/widgets/remembered_tab_controller.dart`); never
  `DefaultTabController` for a screen's main tabs.
- **Scroll position and collapsed sections**
  (`ui/lib/src/widgets/remembered_view.dart`): give a screen's scroll view a
  `RememberedScrollController` (or wrap a stateless one in
  `RememberedScroll`), and keep collapsed categories in a
  `CollapsedSections`, each under a key like `'smithingScroll'`. Give each
  tab its own key.
- Do not add UI choices to `GlobalState` or invent another store; the solver
  clones `GlobalState`, and a second mechanism is one more place to forget.

Every remembered choice gets a harness test: change it, `t.goTo` another
route and back, assert it is still set (see `remembered_view_test.dart`,
`remembered_selection_test.dart`, `remembered_layout_test.dart`).

## Desktop layouts

Pages should use a wide window, not stretch one column across it. Lists go in
`TileColumns`, and a page that picks from a list uses `DetailAndList`, which
puts what is picked beside the list (both in
`ui/lib/src/widgets/wide_layout.dart`). Check both sizes with the screenshot
tool.

## Playful animations

`ui/lib/src/widgets/flourishes.dart` holds the animations that are only for
fun: items flying to the bank (`FlightLayer`, from a `FlightAnchor`) and
`Confetti`. `ShuffleSlide` slides a grid's cells when their order changes. Each
must check `flourishesOn` (the player's setting and the device's reduced
motion), take no taps and end by itself.

## Testing

- `GlobalState.test()` factory for test fixtures with custom registries
- `test_helper.dart` for common utilities

### UI tests

`ui/test/helpers/ui_harness.dart` pumps real screens against a real `Store`,
real registries and the real router, offline (images show their fallback,
preferences live in memory). Run `dart run ../logic/tool/warm_cache.dart
.cache` from `ui/` first. See `ui/test/screens/harness_examples_test.dart`.

```dart
testScreen('tapping a tree starts it', (t) async {
  await t.pumpRoute('/woodcutting', t.state()); // or t.pump(widget, state)
  await t.tap(find.text('Normal Tree'));        // taps, then pumpAndSettle
  expect(t.store.state.isActive, isTrue);       // assert on the real state
});
```

- `t.state(...)` wraps `GlobalState.test`; call that with `t.registries` for
  anything it does not expose.
- `t.goTo('/bank')` navigates with the same store: use it to test that a
  screen remembers selections, sorts and filters when the player leaves and
  comes back (the game should remember, unlike Melvor).
- `size: UiTester.wide` gives the desktop layout (sidebar, details panels).
- Onboarding tips (`ui/lib/src/widgets/onboarding.dart`) are off in the
  harness; pass `tips: true` to test them.
- Layout overflows are ignored (the test font is wider than the real one);
  pass `strictLayout: true` to make them fail.
- Finders match on visible text, so prefer `find.text` / `find.widgetWithText`.

## Rules

- **Never check in Melvor assets**: no images, audio, data files or text copied
  from the game, in the repo or in PRs. They aren't ours. The app loads them
  from Melvor's own servers when it runs, and tests read a local cache that
  git ignores. This is a fan-made game with a better UI, not a way around
  Melvor's copyright.
- Create tools in the `tool` directory so they can use package: imports. Check
  in any script worth running twice, with its usage in its header; scratch
  folders don't survive a reboot.
- Never support legacy paths or formats unless explicitly requested.
- Run `dart format .` from the repo root before committing. CI enforces formatting.
- Whoever lands a PR also removes its worktree and local branch: `tool/land.sh`
  does, or from the main checkout, `git worktree remove <path>`, then `git branch -D <branch>`. Claude
  Code keeps a subagent's worktree once it has changes, even after the PR
  merges, so the session that started the subagent does this. Delete scratch
  files first; if there is unmerged work, leave the worktree and say so.

## Engineering Practices

When making changes to Impression, you **MUST** follow these practices:

1. **Write tests for all behavior changes**: All behavior changes require accompanying tests. Run them using `dart test` or `flutter test`.
2. **Don't Repeat Yourself (DRY)**: Do not repeat code. If you find yourself writing the same code in multiple places, refactor it into a reusable function or component.
3. **Commit and push after each logical change**: Do not stack a massive list of changes. Keep your commits atomic, well-described, and push them to remote.
4. **Reflect on changes and file GitHub issues**: As you work, you will notice technical debt, missing features, edge cases, or potential refactors. You must identify these and file GitHub issues for future work rather than ignoring them or going down a rabbit hole.