# Release And CI

## Branches

- **`main`**: the development branch for features, fixes, and docs. **Never commit `pubspec.yaml` version bumps to it.**
- **`release`**: the branch releases are published from, stable and beta. All `chore(release)` version bump commits and
  release tags live on it. **Never merge `release` back into `main`.**

## Release Process

To cut a new release (stable or beta):

```bash
git switch -C release main
# Bump version in pubspec.yaml to 100.x.y+YYYYMMDDNN
git commit -m "chore(release): 100.x.y" pubspec.yaml
# Push only the release branch first; rebuilding it may require a leased force push.
git push --force-with-lease origin release
# Create and push the release tag immediately; the tag workflow runs checks and packaging.
git tag v100.x.y
git push origin v100.x.y
git switch main
```

Push the `release` branch first, then create and push the release tag without waiting for branch CI. The tag workflow
runs the required checks and packaging before publishing release assets. If tagged CI fails, fix the cause on `main` and
prepare a new release version and tag; never move or reuse a pushed tag.

For beta releases, keep `pubspec.yaml` on the numeric base version (`100.x.y+YYYYMMDDNN`) and put the prerelease suffix
only in the tag (`v100.x.y-beta.N`), because native package formats do not share one prerelease syntax. The files are
named after the base version, while the download path holds the tag. Increment the `NN` build portion for every pushed
beta attempt so Android `versionCode` keeps increasing.

## What A Tag Runs

Pushing the tag starts `.github/workflows/build.yaml`, which publishes to GitHub Releases alone:

1. `version` takes `vX.Y.Z` or `vX.Y.Z-beta.N` and fails unless `X.Y.Z` is the version in the tagged `pubspec.yaml`.
   The build number comes from that file as well, so raise it for every pushed tag: Android refuses an update with a
   lower versionCode.
2. `build` packages the enabled platforms once the check jobs have passed. The app's version name stays `X.Y.Z` for a
   beta too, so the packager hands the build its tag as `RELEASE_TAG`, and the update check compares that tag.
3. `upload` merges the per-platform manifests, writes the notes, runs `dart run tool/package.dart check dist` and
   publishes. A tag with a `-` becomes a prerelease and never the latest release.

`.github/scripts/generate_release_notes.sh` lists the commit subjects since the latest published release, grouped by
type. It compares patches, so a commit that shipped before and was only rebased is not listed again. The job adds a
table of the packaged files. The update dialog shows the bullets of that body.

### Released Platforms

`.github/release_matrix.json` lists every package the project can build, with its runner. A release builds the rows with
`"enabled": true`, currently Android arm64 and Windows x64. To release a platform again:

1. Start `build` by hand on `main`. A push compiles only the Windows app; a run started by hand compiles the Linux
   and macOS apps too, so breakage shows before a tag does.
2. Set `enabled` to `true` in its row and update the download tables of both READMEs.

Nothing else depends on the choice: the download table comes from the packaged files, `check` reads the same rows, and
`test/tool/release_contract_test.dart` plans every row, enabled or not.

### In-App Update

The app checks the releases of `repository` in `lib/common/constant.dart`, and the update channel in the general
settings picks what it offers. Stable asks for `releases/latest`.
Prerelease reads the release list and takes the highest version among stable and prerelease releases,
counting only releases whose checksum file is uploaded. Once the API's unauthenticated hourly quota is spent, it falls
back to `releases.atom`, which is not counted but carries no notes and lists bare tags too, so a tag counts there only
after a HEAD request finds its checksum file.

### Release File Names

The in-app updater finds its file by name: `selfUpdateAssetFor` in `lib/common/release_asset.dart` names the APK,
Windows installer or macOS disk image it downloads and verifies against `FlClash-<version>-SHA256SUMS`.
`dart run tool/package.dart check dist` fails when the merged release lacks one of an enabled platform or its checksum
file misstates an installer; the upload job runs it before it publishes anything. Released apps keep looking up the names
they shipped with. When the updater cannot find its file, it opens the release page and says to download the update there.

## CI

Every branch push to `origin` runs the check jobs, and so does starting `build` by hand on a branch. Release builds run
only for `v*` tag pushes; pull requests trigger nothing.

GitHub can stop running a fork's workflows over Actions usage. The Actions page then says so, a push starts no run, and
a maintainer has to switch them on again there. Pushes made meanwhile are not replayed, so start `build` by hand on the
branch afterwards. A commit without a run of its own is unverified; report it that way.

The `dart` job performs these root-package checks in order:

```bash
bash tool/hooks/test.sh
bash .github/scripts/generate_release_notes_test.sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test tool plugins
flutter analyze --no-fatal-infos
dart run tool/test.dart -- --reporter expanded --coverage
dart run tool/check_coverage.dart coverage/lcov.info 75
```

`tool/hooks/` holds the scripts the git hooks run, and `tool/hooks/test.sh` runs every `*_test.sh` beside them, so a
new hook script needs only its test file next to it, not a workflow step.

Root analysis excludes `plugins/**`, and root tests do not discover nested
plugin packages, so parallel jobs validate the rest from their own package
directories: `plugins` (local Flutter packages and the setup build tool), `go`
(the Core wrapper and the core's `tunnel` package, plus a vet of the Android files), `android` (JVM unit tests
for `:common`, `:service` and `:app`, with the Flutter compile tasks excluded
and the gomobile AAR built for one ABI), `rust` (both crates), and a
Windows runner for the helper's `windows-service` feature. On branch pushes a
`desktop` job also compiles a debug build of the Windows app, and a run started
by hand adds Linux and macOS; a tag skips it, since its release builds compile
the same native code. A tag's release builds start once every check job has
passed, and `upload` publishes once every build has.

`bash tool/check_plugins.sh` is that plugin gate, and CI runs the same script.
It discovers every `plugins/*/pubspec.yaml`, analyzes each package, and runs
`flutter test` wherever a `*_test.dart` sits anywhere under its `test/`. Adding a
plugin package needs no workflow edit.

### CI Caches

A run restores only cache entries saved on its own branch or tag, or on the default branch (`main`), and the
repository holds 10 GB before evicting the least recently used entries. Every release is a new tag that no later run
reads from, so `BRANCH_CACHE` turns caching off in tag runs, whose entries would evict what `main` saved. Release builds
therefore start cold; branch runs keep the caches.

- setup-go keys its entry on the `cache-dependency-path` files alone and saves only on a miss, so jobs listing the
  same files share one entry holding the build cache of whichever finished first. `desktop` and `android` each add
  the file that drives their Core build to get an entry of their own.
- setup-gradle writes only on the default branch, and other branches read what it saved. Its entries are keyed by job,
  which is one more reason the release build gains nothing from caching.
