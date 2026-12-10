// Runs the resume benchmark compiled to JavaScript (dart2js, what the web
// build ships today) and WebAssembly (dart2wasm), under Node.
//
// Usage (from logic/, after tool/warm_cache.dart; needs node on PATH):
//   dart run tool/benchmark_web.dart [--target=js,wasm] [benchmark options]
//
// Benchmark options are those of tool/benchmark_resume.dart, e.g.
//   dart run tool/benchmark_web.dart --target=js --hours=24,72 --save=lateGame
//
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:logic/src/data/file_cache.dart';
import 'package:path/path.dart' as p;

const _runner = '''
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import {pathToFileURL} from 'node:url';

const [target, dir, demo, full, language, ...args] = process.argv.slice(2);
globalThis.benchMelvorDemo = fs.readFileSync(demo, 'utf8');
globalThis.benchMelvorFull = fs.readFileSync(full, 'utf8');
globalThis.benchMelvorLanguage = fs.readFileSync(language, 'utf8');
globalThis.benchArgs = args;
if (target === 'js') {
  globalThis.self = globalThis;
  vm.runInThisContext(fs.readFileSync(path.join(dir, 'bench.js'), 'utf8'));
} else {
  const loader = await import(pathToFileURL(path.join(dir, 'bench.mjs')));
  const app = await loader.compile(fs.readFileSync(path.join(dir, 'bench.wasm')));
  (await app.instantiate({})).invokeMain();
}
''';

Future<void> main(List<String> args) async {
  var targets = ['js', 'wasm'];
  final benchArgs = <String>[];
  for (final arg in args) {
    if (arg.startsWith('--target=')) {
      targets = arg.substring(9).split(',');
    } else {
      benchArgs.add(arg);
    }
  }

  final data = p.join(defaultCacheDir.path, 'assets', 'data');
  final demo = p.join(data, 'melvorDemo.json');
  final full = p.join(data, 'melvorFull.json');
  final language = p.join(defaultCacheDir.path, languageDataPath);
  if (!File(full).existsSync() || !File(language).existsSync()) {
    print('No game data in $data: run dart run tool/warm_cache.dart first.');
    exit(1);
  }

  final dir = await Directory.systemTemp.createTemp('benchmark_web');
  try {
    final runner = File(p.join(dir.path, 'runner.mjs'))
      ..writeAsStringSync(_runner);
    const source = 'tool/benchmark/resume_web_main.dart';
    for (final target in targets) {
      final compile = switch (target) {
        'js' => ['compile', 'js', '-O4', source, '-o', '${dir.path}/bench.js'],
        'wasm' => [
          'compile',
          'wasm',
          '-O2',
          source,
          '-o',
          '${dir.path}/bench.wasm',
        ],
        _ => throw ArgumentError('Unknown target $target (js or wasm)'),
      };
      final built = await Process.run(Platform.resolvedExecutable, compile);
      if (built.exitCode != 0) {
        print('${built.stdout}${built.stderr}');
        exit(built.exitCode);
      }
      print('== $target');
      final node = await Process.start('node', [
        runner.path,
        target,
        dir.path,
        demo,
        full,
        language,
        ...benchArgs,
      ], mode: ProcessStartMode.inheritStdio);
      final code = await node.exitCode;
      if (code != 0) exit(code);
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}
