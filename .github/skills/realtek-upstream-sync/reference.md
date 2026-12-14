# Reference: how the sync machinery actually works

Load this when the six-step procedure in [SKILL.md](SKILL.md) is not enough —
a patch will not apply, a fix needs to be added, or CI is red.

## Anatomy of a fix patch

```
# local-fix: <id from fixes.json>
# file:    <the one file it touches>
# why:     <the failure a future maintainer would otherwise not understand>
# anchors: <stable landmarks near the change>
# notes:   <style/replay constraints>
--- a/r8152.c
+++ b/r8152.c
@@ -26582,8 +26582,13 @@ static void rtl8152_get_drvinfo(struct net_device *netdev,
```

- `#` comment lines: `git apply` and `patch` both ignore text before the diff, and
  the comment block is what makes a patch self-explaining years later. Keep them.
- **No `index` line.** An `index abc1234..def5678` line makes `git apply --3way`
  demand blobs that only exist in the repository that produced the patch. Plain
  `git apply` needs only the context lines.
- Line numbers in `@@` are a hint, not a requirement: `git apply` searches for the
  context and reports the offset. It fails only when the *context* changed.
- Applied with `git apply --ignore-space-change --whitespace=nowarn`, so CRLF vs
  LF checkouts (Windows `core.autocrlf`) do not matter. Last resort is
  `patch -p1 --fuzz=3`, which tolerates 3 lines of changed context — if that is
  what made it fit, read the result and re-position the hunk deliberately.
- One fix per patch, one file per patch. A patch that touches two files hides
  which registry entry it belongs to.

## Test a patch offline before committing it

```sh
tmp=$(mktemp -d) && cp /path/to/pristine/drop/{r8152.c,50-usb-realtek-net.rules} "$tmp"/
cd "$tmp"
git apply -p1 --ignore-space-change --verbose /path/to/repo/local-fixes/patches/0003-*.patch
# confirm the result equals what the fork had:
diff <(sed 's/\r$//' "$tmp/r8152.c") <(sed 's/\r$//' /path/to/repo/r8152.c)
# and that it reverse-applies cleanly out of the fork's tree:
cd /path/to/repo && git apply --reverse --check --ignore-space-change local-fixes/patches/0003-*.patch
```

Both checks passing means the next import will replay it without a human.

## Registry fields (`local-fixes/fixes.json`)

| Field | Purpose |
| --- | --- |
| `id` | stable key, used in CI output, PR bodies and `--json` |
| `kind` | `build-compat` \| `device-support` \| `runtime-fix` \| `packaging` |
| `status` | `local-only` \| `upstream-carried` \| `upstream-submitted` \| `dropped` |
| `why` | the failure mode, written for someone who has never seen the bug |
| `anchors` | function names / comments to re-find the spot when code moves |
| `expect[]` | literal `contains` strings + `minCount` that prove the fix is present |
| `verify` | how to *prove* it works, not just that the string is there |
| `patch` | replayable diff, or `null` when the fix is too scattered to replay |
| `upstreamIssue` | link so a later sync can demote the entry to `upstream-carried` |

`expect` strings are matched as literal substrings on the checked-out file.
Choose the shortest string that is unambiguous, without line numbers, and never
one that a reformat would break. `minCount` guards against a partial import
(e.g. one of two `strlcpy` guards surviving).

## Version comparison

Tags are `vMAJOR.MINOR.PATCH` optionally with a `.YYYYMMDD` suffix. Compare with
`sort -V` on the tag minus the leading `v`; the suffix makes a tag newer than its
own base:

```sh
printf '%s\n%s\n' "${a#v}" "${b#v}" | sort -V | tail -1     # the newer one
```

## Recovering a fix that an import already destroyed

```sh
git log --oneline -- 50-usb-realtek-net.rules          # find the commit that added it
git show <bad-import>^:50-usb-realtek-net.rules > before.rules
diff before.rules 50-usb-realtek-net.rules            # exactly what the drop erased
git diff <bad-import>^ <bad-import> --stat            # how wide the damage was
```

Restore it, register it, and note in the PR that it was recovered rather than
replayed — those are the ones most likely to be lost a second time.

## How the automation fits

| Piece | Trigger | What it does |
| --- | --- | --- |
| `.github/workflows/upstream-release-watch.yml` | cron 03:17 UTC, or manual | compares the newest upstream release with `upstream.trackedRef`, opens one issue per new ref, assigns `copilot` |
| Copilot coding agent | that issue being assigned | runs this skill, pushes `sync/r8152-<ref>`, opens a PR |
| `.github/workflows/copilot-setup-steps.yml` | before every agent session | installs build-essential + kernel headers so the agent can compile |
| `.github/workflows/ci.yml` | every push and PR | registry check, patch replay dry-run, udev lint, build on 22.04 and 24.04 |
| `local-fixes/fixes.json` | always | the contract all four of the above read |

The loop is closed by the registry: CI and the agent trust it, so the only place
a fix has to be declared is once.

## Adding a new local fix end to end

1. Reproduce the failure and fix it in the vendor file, matching local style.
2. `bash scripts/build-driver.sh`.
3. `bash scripts/refresh-patches.sh <pristine-drop-dir>` to build the patch file
   (or `git diff -- <file>` and clean it up by hand: `#` header, `a/`+`b/` paths,
   no `index` line, as little context as possible).
4. Add the registry entry with `expect` strings you can defend.
5. `bash scripts/check-local-fixes.sh` → new id prints `OK`.
6. `bash scripts/apply-local-fixes.sh` → prints `PRESENT` (proves idempotency).
7. If it is upstreamable, open the PR against `wget/realtek-r8152-linux` and put
   the link in `upstreamIssue`.

## When to demote a fix to `upstream-carried`

Only with evidence in the PR: the new drop already contains your `expect`
strings, or the upstream release notes/PR say so. Keep the `expect` entries —
they are what tells you the day upstream drops it again. `dev-set-mac-address-6-16-compat`
and `kernel-6-4-10-6-9-compat-guards` are in that state today: replayed by
upstream, still checked by us.

## Measured drift: `v2.20.1.20250814` → `v2.22.1`

Measured against upstream master `48b2c25` (tag `v2.22.1.20261021`,
`DRIVER_VERSION "v2.22.1" (2026-06-03)`), not guessed. This is what one real sync
looks like, and the reason each safeguard is here.

| Question | Answer |
| --- | --- |
| Does upstream carry our `strlcpy` fix? | **no** - 0 occurrences of `strlcpy` in `r8152.c` |
| Does upstream carry the ASUS `0b05` rule? | **no** - added by `44b51ee` (#46), deleted again by `328eb09` "Import version 2.22.1" |
| Patch 0001 hunk 1 (`rtl8152_get_drvinfo`) | applies, offset +4808 lines |
| Patch 0001 hunk 2 (`RTLTOOL_USB_INFO`) | needs `patch --fuzz`: upstream turned the following line into `ret = pla_ocp_read(...)` |
| Patch 0002 (udev) | applies cleanly |
| Upstream's own 6.16 `dev_set_mac_address` guard | present but refactored (`ss` variable, `(struct sockaddr *)` casts) - check the guard, never the cast |
| Import diffstat | 4 vendor files, `r8152.c` +5900 / -767 |
| Registry before → after replay | `2/4` → `4/4` |

The fixes upstream could have taken never arrive, the code around them moves by
thousands of lines, and an upstream-carried compat fix can change shape without
changing meaning. Narrow patches, a registry matched on semantics rather than
literal casts, and a build gate are what survives that.

