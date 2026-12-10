// Benchmarks resuming after an absence, on an empty and a late-game save.
//
// Usage:
//   dart run tool/benchmark_resume.dart [skill:Action Name ...] [options]
//   dart --observe run tool/benchmark_resume.dart --profile [options]
//
// For numbers comparable across changes, compile it first:
//   dart compile exe tool/benchmark_resume.dart -o /tmp/bench && /tmp/bench
//
// The same suite runs compiled to JavaScript and WebAssembly with
// tool/benchmark_web.dart. Analyze a profile with
//   dart run tool/analyze_profile.dart cpu_profile.json
//
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:logic/src/data/registries_io.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

import 'benchmark/resume_benchmark.dart';

void main(List<String> args) async {
  final profile = args.contains('--profile');
  final options = SuiteOptions.parse(
    args.where((a) => a != '--profile').toList(),
    print,
  );
  if (options == null) exit(64);

  final registries = await loadRegistries();

  ({VmService service, String isolateId})? profiler;
  if (profile) {
    final uri = (await Service.getInfo()).serverWebSocketUri;
    if (uri == null) {
      print('--profile requires the VM service: run with dart --observe');
      exit(1);
    }
    final service = await vmServiceConnectUri(uri.toString());
    final id = (await service.getVM()).isolates!.first.id!;
    await service.clearCpuSamples(id);
    profiler = (service: service, isolateId: id);
  }

  runSuite(registries, options, log: print);

  if (profiler != null) {
    final samples = await profiler.service.getCpuSamples(
      profiler.isolateId,
      0,
      ~0 >>> 1,
    );
    File('cpu_profile.json').writeAsStringSync(jsonEncode(samples.json));
    print('CPU profile written to cpu_profile.json');
    await profiler.service.dispose();
    // --observe keeps the VM service alive.
    exit(0);
  }
}
