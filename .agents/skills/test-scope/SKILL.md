---
name: test-scope
description: Use when about to run `flutter test`, `dart run tool/test.dart`, `go test`, `cargo test`, Gradle unit tests or `tool/check_plugins.sh`; when deciding which checks a change needs, including changes under `core/`, `android/`, `plugins/`, `services/helper`, `tool/` or `.github/`; before sending a change for review or reporting it done; or when a run lists files that failed in a shared isolate.
---

# Test Scope

Size every check to the change. The commands live in `.agents/commands.md` (Testing, Native Component Verification,
Verify) and `make help`; this skill decides which of them a change runs and where.

`AGENTS.md` sets the limit: the host runs format and syntax checks, static analysis, and affected Dart tests that load
no native library, with both build hooks off (Local preflight in `.agents/commands.md`). Everything else runs in CI.

## What a Change Runs

| Change under | Checks | Where |
|---|---|---|
| `lib/`, `test/`, `arb/`, `assets/` | Which Tests below, `flutter analyze --no-fatal-infos` | host |
| an `rsFeature` check or code behind one | the `rsFeature` pass below; `make strip-check` | host; CI |
| `plugins/prism_ui`, `plugins/code_forge`, `plugins/dynamic_color`, Dart in `plugins/rust_api` | analysis in the package and the root `test/plugins/` files that load no native library; `make plugins-check` | host; CI |
| `plugins/setup` | `dart analyze` and `dart test` in `plugins/setup/setup_hooks` | host |
| `plugins/rust_api/rust` | `cargo fmt -- --check`; `make rust-check` and the root tests that load the library, such as `test/plugins/code_forge/` and `test/core/desktop/ipc_native_test.dart` | host; CI |
| `services/helper` | `cargo fmt -- --check`; `make rust-check` and the `windows-service` tests | host; CI |
| `core/*.go`, the `core/mihomo` pointer | `make core-check` and the root tests that read Go sources: `test/core/protocol_contract_test.dart`, `test/models/` and `test/providers/custom_state_test.dart`; `make core-test` | host; CI |
| `android/` | the JVM unit tests, which compile the touched modules | CI; the user's device for system callbacks such as always-on VPN, revoke, the permission UI, rapid start and stop |
| `linux/`, `macos/`, `windows/`, `plugins/*/{linux,macos,windows}` | `flutter build <platform> --debug` | CI's `desktop` job |
| `tool/` scripts, `Makefile` | `test/tool/` | host |
| `tool/package.dart` and packaging config | `test/tool/`, a `DRY=1` package target; a real package | host; CI on a tag |
| `tool/hooks/` | `make hooks-test` | host |
| `site/` | `test/tool/site_palette_test.dart`, `test/tool/site_shapes_test.dart` | host |
| `.github/scripts/`, `.github/ISSUE_TEMPLATE/` | the `*_test.sh` beside a script, `node --test .github/scripts/` | host |
| `.github/workflows/` | none locally; only a run proves it | CI |

- Where a row names both, the host runs what stands before the semicolon.
- Every branch push to `origin` runs all check jobs. A push that starts no run proves nothing; see Fork CI differences
  in `AGENTS.md`.
- Report a check you did not run as skipped or left to CI, with the reason: the host limit, a missing toolchain
  (`make doctor` names it), another platform, or no device. Never report it as passed.

## Which Tests

The root package's Flutter and Dart tests, sized to the change.

- While editing, run only the tests of the files you changed: the mirrored path (`lib/a/b.dart` →
  `test/a/b_test.dart`), test files named for the same feature, and tests that import a changed file directly.
- Before reporting a change done, run the test directories it touches with `dart run tool/test.dart <dir>...`, leaving
  out files that load the Rust library and adding `test/lint` whenever `lib/` changed, since those tests scan all of
  `lib/`. Name the directories and the test count from the run's last line in the report.
- Never run the full suite on the host: CI's `dart` job runs it, with coverage, on every push. A change to a shared base
  is proven only by that run: `pubspec.yaml` and `pubspec.lock`, the build hook in
  `plugins/setup`, models and anything `build_runner` regenerates, `lib/common/` and the barrel files
  (`lib/models/models.dart`, `lib/widgets/widgets.dart` and the like), `plugins/prism_ui`, `analysis_options.yaml` and
  `lint_options.yaml`, and `test/helpers/` or `tool/test.dart`. Over half the test files import a barrel, so no import
  graph narrows such a change.
- Leave a test that only runs on another platform, such as a `cfg(target_os = "linux")` Rust test in
  `plugins/rust_api/rust` or a test that needs a display, to CI's job for that platform.
- A host test never starts the real app or Core and never changes the host's network, proxy or system settings; see
  Running the App Locally and the `@visibleForTesting` seams under Shared Test Isolate in `.agents/rules.md`.

## Reading a `tool/test.dart` Run

The script imports the test files into 32 entrypoints, and the files of one entrypoint share an isolate. When files
fail there, it prints `N file(s) failed in a shared isolate; running them on their own:` with their paths, then runs
them alone, and that run decides the exit code; the bundle failures printed above that line do not.

- `Every file above passes on its own` and exit 0: the run passed. Each listed file leans on, or is broken by, state
  another file left; name it in the report. If the change touched the file or the global it trips on, fix it as Shared
  Test Isolate in `.agents/rules.md` says.
- The rerun fails: a real failure.
- `The run still fails: other failures came from files that ran on their own, or from no file the report names`: a
  real failure whatever the rerun found. Files with a library-level annotation such as `@TestOn` always run alone.
- Passing your own `--file-reporter` turns the rerun off, so any failure fails the run.

After a rerun, report the first run's count and the rerun's result, not just the last line.

## The `rsFeature` Pass

Nothing turns the flag on in this fork, so code behind it needs no work of its own. When a refactor still has to touch
that code, or a test inside `if (rsFeature) { ... }`, also run the tests it reaches with the feature on: set
`const rsFeature = true;` in `lib/common/constant.dart`, run them, and set it back before staging. Report both counts.
The check forms are in rsFeature in `.agents/rules.md`.

## A Worktree Without the Go Core Build

The build hook builds the Go core for every `flutter test`, which needs Go, and on Linux and Windows `cargo`. For a
Dart-only run in a worktree that cannot build it:

1. Check out the submodules at the commits the tree records (`git submodule status`), or extract them from another
   checkout's submodule with `git -C <checkout>/<submodule> archive <commit> | tar -x -C <submodule>`.
   `flutter pub get` needs `plugins/prism_ui`; every `flutter test` needs the asset
   `core/mihomo/component/ca/ca-certificates.crt` and stops at `No file or variants found for asset` without it;
   tests under `test/models/` and `test/providers/` read Go sources under `core/mihomo/`.
2. Turn off both hooks: `perl -pi -e 's/build_assets: true/build_assets: false/' pubspec.yaml`. The editor tests in
   `test/plugins/code_forge/` and `test/core/desktop/ipc_native_test.dart` load the Rust library, so they stay in CI
   (see `.agents/commands.md`).
3. Set them back before staging, and never commit `false`.
