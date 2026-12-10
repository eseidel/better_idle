// The resume benchmark compiled to JavaScript or WebAssembly, so we measure
// what the deployed web build does. Run it with tool/benchmark_web.dart, which
// compiles this file and hands it the game data and arguments through
// globalThis, since neither target can read files.
//
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:js_interop';

import 'package:logic/logic.dart';

import 'resume_benchmark.dart';

@JS('benchMelvorDemo')
external String get _demoJson;

@JS('benchMelvorFull')
external String get _fullJson;

@JS('benchMelvorLanguage')
external String get _languageJson;

@JS('benchArgs')
external JSArray<JSString> get _args;

class _GlobalsCache implements Cache {
  @override
  Future<Map<String, dynamic>> ensureDemoData() async =>
      jsonDecode(_demoJson) as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> ensureFullData() async =>
      jsonDecode(_fullJson) as Map<String, dynamic>;

  // The benchmark only loads the base game, never an expansion.
  @override
  Future<Map<String, dynamic>> ensureExpansionData(Expansion expansion) =>
      throw UnsupportedError('The benchmark does not load $expansion data.');

  @override
  Future<Map<String, dynamic>> ensureLanguageData() async =>
      jsonDecode(_languageJson) as Map<String, dynamic>;

  @override
  void close() {}
}

Future<void> main() async {
  final args = _args.toDart.map((a) => a.toDart).toList();
  final options = SuiteOptions.parse(args, print);
  if (options == null) return;
  final registries = await loadRegistriesFromCache(_GlobalsCache());
  runSuite(registries, options, log: print);
}
