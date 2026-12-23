# Fork Maintenance

This is a hard fork of FlClash v0.9.5 (`deba70d8`), the last stable upstream release on the mihomo core. Upstream, now
`concord-net/FlClash`, replaced the core with Concord, written in Rust, in v0.9.6.

## Core Fork

`core/mihomo` is [lim-kim930/mihomo](https://github.com/lim-kim930/mihomo), our fork of
[MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo). Its branches are named after the mihomo release they sit on:
`curate/v1.19.35` is that release plus 12 patches, eleven inherited from the Core of FlClash v0.9.5 and our
`tunnel.MatchRoute`. The gitlink pins the exact Core commit; `.gitmodules` records the URL and branch.

`core/rule_lookup.go` and the exit check in `core/route.go` call `tunnel.MatchRoute`. It reuses the live metadata
preprocessing and rule matcher under the Core configuration lock, without dialing the destination. DNS resolution may
still occur.

To move to a newer mihomo release, rebase the patches onto its tag, never onto the tip of `Alpha`:

```bash
cd core/mihomo
git fetch upstream --tags    # MetaCubeX/mihomo
git switch -c curate/v1.19.Y curate/v1.19.X
git rebase --onto v1.19.Y v1.19.X
git push -u origin curate/v1.19.Y
```

- Push the Core branch before the parent commit that pins it, or CI cannot fetch the submodule.
- Update the gitlink, the branch in `.gitmodules`, `core_version` in `build_config.yaml` and the Core link on the About
  page in one parent commit.
- A release brings new config keys, and `go mod tidy` in `core/` may be due. `test/models/` fails on a new DNS, NTP or
  sniffer key and `test/providers/custom_state_test.dart` on a new proxy type. Nothing catches a new TUN key, a new
  option of a proxy type or a gap in the config editor's completion (`lib/features/editor/clash_schema.dart`), so
  compare the core's structs between the two releases for those.
- Review changes to metadata preprocessing, rule matching and configuration locking for compatibility with
  `MatchRoute`. Verify native routing lookup and platform builds in remote CI. Local Dart routing tests use a mock Core
  with both native build hooks disabled.
- Commit Core patches under our own identity, ported ones included (`git commit --amend --reset-author`), and record
  their source in this repository.
- Never rewrite or delete a pushed Core branch: release tags pin commits that only our fork holds. v100.0.8 to
  v100.0.19 pin a Core repository that is deleted, so they can no longer be built from GitHub.
- Older revisions, every tag up to v100.0.19 included, keep the Core under another path. With `submodule.recurse` on,
  set `submodule.active` to `core/mihomo` and `plugins/prism_ui` instead of `.`, or checking one out fails halfway and
  leaves the tree modified.

## UI Library Fork

`plugins/prism_ui` is [lim-kim930/prism_ui](https://github.com/lim-kim930/prism_ui), our fork of
`chen08209/prism_ui`. Our commits go on its branch `curate/v0.1.3`, which starts at the commit FlClash v0.9.5 pinned.
Its `main` is the original's and runs ahead of what this app is written against, so never move the pin there without
adapting the app. As with the Core, push a commit there before the parent commit that pins it, and never rewrite a
pushed branch.

## Upstream Fixes

Upstream's code after v0.9.5 is written against Concord, so rebasing onto `upstream/main` or merging it would bring the
new core in. Take single fixes instead:

```bash
git fetch upstream --tags --no-recurse-submodules
git cherry-pick -x <commit>
```

A fetch that recurses fails on submodule commits upstream's server does not offer. When a pick conflicts beyond a few
hunks, rewrite the change by hand and name the upstream commit in the message.

## Recorded Conflict Resolutions

`rerere.enabled` is set on this repository, so git silently replays past
conflict resolutions. It applies them without prompting, and a wrong resolution
gets memorized the moment it is staged. Before every `git rebase --continue` or
`git cherry-pick --continue`, inspect what it filled in:

```bash
git rerere diff      # what rerere applied this time
git diff --cached    # the staged result
```

Never stage a rerere-filled file unread. Use `git rerere forget <path>` to drop
a bad recorded resolution.
