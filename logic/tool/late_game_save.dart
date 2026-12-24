// Prints a late-game save as JSON, for ui/tool/screenshot. Names the
// expansions it plays, or none for the base game (from logic/):
//
//     dart run tool/late_game_save.dart throneOfTheHerald atlasOfDiscovery \
//       > /tmp/late_game.json
import 'dart:convert';
import 'dart:io';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';

Future<void> main(List<String> args) async {
  final registries = await loadCachedRegistries(
    expansions: {for (final name in args) Expansion.values.byName(name)},
  );
  stdout.writeln(jsonEncode(lateGameState(registries).toJson()));
}
