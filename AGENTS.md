# AGENTS.md

This file is the entry point for AI coding agents working in this repository. Keep it small: each rule below is the
one-line form, and its explanation lives in the linked `.agents/` file.

FlClash is a proxy client on the mihomo core, built with Flutter for Android, Windows, macOS and Linux. This repository
is a hard fork that stays on mihomo; see [Fork](#fork).

## Start Here

Read [.agents/rules.md](.agents/rules.md) before changing code. Read the others only when the task touches their area:

| Task | Read |
| --- | --- |
| Widgets, screens, icons, shapes, text styles | [ui-rules.md](.agents/ui-rules.md), skill `ui-work` |
| Fills, borders, selection and status colors | [surfaces.md](.agents/surfaces.md) |
| Motion, long lists, dropped frames, isolates | [frame-budget.md](.agents/frame-budget.md), skill `ui-performance` |
| iOS-style surfaces and their motion | [ios-measurements.md](.agents/ios-measurements.md) |
| UI text | skill `localization` |
| Core, its processes, Android services, desktop IPC, Helper, tray, VPN | [core-rules.md](.agents/core-rules.md), skill `core-platform` |
| A setting the Core or the Android VPN reads | [setting-changes.md](.agents/setting-changes.md) |
| The format of stored settings, the database schema | [migrations.md](.agents/migrations.md) |
| Writing a test | [testing.md](.agents/testing.md) |
| Choosing which checks to run, reading a test run | skill `test-scope` |
| Building, code generation, native checks, app icons | [commands.md](.agents/commands.md) |
| A release, its platforms, the CI workflow | [release.md](.agents/release.md) |
| `core/mihomo`, `plugins/prism_ui`, a fix from upstream | [fork.md](.agents/fork.md) |
| A dependency | [dependencies.md](.agents/dependencies.md) |
| The Flutter version | [dependencies.md](.agents/dependencies.md), [flutter-upgrade.md](.agents/flutter-upgrade.md) |
| These documents, the skills, worktrees | [agent-config.md](.agents/agent-config.md) |

[architecture.md](.agents/architecture.md) says how each subsystem works. It is about 200 KB, so list its headings with
`grep -n '^#' .agents/architecture.md` and read only the sections the task needs.

The skills are in `.agents/skills/`; `.claude/skills/` symlinks expose them to Claude Code.

## Everyday Commands

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test tool plugins
flutter analyze --no-fatal-infos
dart run tool/test.dart test/widgets test/lint   # these paths; the whole suite without any
dart run build_runner build                      # after changing a model, a provider or the database schema
flutter gen-l10n                                 # after changing arb/
```

## Highest Priority Rules

- Implement an explicitly requested, scoped, low-risk change directly. Do not require brainstorming, design documents,
  implementation plans, multiple-option proposals, or repeated confirmation; ask only when ambiguity, destructive
  impact, extra authority, or scope expansion could change the result.
- The request sets the scope: an unrequested fix, cleanup, or refactor is a follow-up in the summary. Edit surgically,
  keep scratch checks out of the repository, and add a test only for logic that is easy to get wrong.
- A comment carries only what the code cannot say; never restate the code, narrate the change, or keep commented-out
  code.
- Start FlClash on the host only as a safe mode build, and end only processes you started, by recorded pid; never kill
  by name. See Running the App Locally in [rules.md](.agents/rules.md#running-the-app-locally).
- Builds, packaging and tests that load a native library run in remote CI. The format check, the analyzer and every
  other Dart test may run locally, the full suite included. Turn both native build hooks off for the tests and restore
  `pubspec.yaml` afterwards; see [local preflight](.agents/commands.md#local-preflight-without-go-or-rust).
- Use `flutter test`, not `dart test`. Run code generation after changing models, providers, or the database schema,
  and never edit generated files.
- Desktop Core process convergence belongs to `lib/core/desktop/` and Android service intent arbitration to
  `ServiceState`; UI and providers request transitions, never own them. Keep start/stop/restart latest-intent-safe.
  See Lifecycle Rules in [core-rules.md](.agents/core-rules.md#lifecycle-rules).
- Commits follow Conventional Commits, and an agent-assisted commit ends with a `Co-authored-by` trailer naming the
  coding agent. See Commit Messages in [rules.md](.agents/rules.md#commit-messages).
- Never write machine-local identifiers into the repository: the home directory or user name, an absolute checkout
  path, the host name, or a personal email. Use `$HOME`, a repository-relative path, or a placeholder.
- Round every corner with a superellipse from `prism_ui/lib/shape.dart`; `test/lint/superellipse_corners_test.dart`
  enforces it. See Corner Radius in [ui-rules.md](.agents/ui-rules.md#corner-radius).
- Anything that moves drops no frame while it moves and at most one as it starts (8 ms of UI work at 120 Hz). See
  [frame-budget.md](.agents/frame-budget.md).
- Follow `lint_options.yaml`: single quotes, trailing commas, `child:` last, no `print()`, const/final, declared return
  types.
- Before reporting done, run `flutter analyze --no-fatal-infos` and the tests the change reaches, scoped with
  [.agents/skills/test-scope/SKILL.md](.agents/skills/test-scope/SKILL.md). Report only what failed and what is still
  unverified.

## Fork

Upstream replaced the mihomo core with Concord, written in Rust, after v0.9.5. We stay on mihomo and maintain this
repository, `core/mihomo` and `plugins/prism_ui` ourselves; [fork.md](.agents/fork.md) has the procedures.

- The fork has no users beyond its maintainer: compatibility code and release polish count only for the maintainer's own
  devices.
- Never merge upstream or rebase onto it. Take single fixes with `git cherry-pick -x`.
- `AGENTS.md` and `.agents/` are maintained here. Upstream's later copies describe Concord, so never sync them over.
- Call the core mihomo in names, paths and texts. Its former name stays only in the `clashmeta://` link scheme, which
  subscription sites link to.
- Patch `core/mihomo` only for a feature that has nowhere else to live. Push a submodule commit before the parent commit
  that pins it, and never rewrite or delete a pushed branch of a submodule.
- Git replays recorded conflict resolutions (`rerere`). Read `git rerere diff` and `git diff --cached` before continuing
  a rebase or a cherry-pick.
- Develop on `main`. Version bumps and release tags live only on `release`, which is never merged back, and a pushed tag
  is never moved or reused; see [release.md](.agents/release.md).
