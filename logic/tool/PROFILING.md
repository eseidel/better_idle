# Resume Profiling Tools

Tools for benchmarking and profiling the tick resume path. Run from `logic/`.

## Benchmark

Measure how long a resume takes, on an empty save and a late-game one (every
skill 99, every pet and shop purchase, full gear, a familiar, a potion and
mastery 99), for woodcutting, mining, smithing and combat by default:

```sh
dart run tool/benchmark_resume.dart [skill:Action Name ...] [--save=empty,lateGame] [--hours=24,72,168] [--json]
```

Compile it (`dart compile exe`) for numbers worth comparing. The deployed web
build is dart2js, so measure there too; this compiles the same suite to
JavaScript and WebAssembly and runs it under Node:

```sh
dart run tool/benchmark_web.dart [--target=js,wasm] [benchmark options]
```

## CPU Profile

Capture a Dart VM CPU profile and analyze hot spots:

```sh
dart --observe run tool/benchmark_resume.dart --profile
dart run tool/analyze_profile.dart cpu_profile.json
```

The analyzer prints top functions by inclusive (time in call tree) and
exclusive (self time) sample counts, filtered to `package:logic`.
