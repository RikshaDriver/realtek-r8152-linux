---
name: realtek-upstream-sync
description: Import a newer Realtek r8152 vendor drop (a wget/realtek-r8152-linux release tag or a Realtek tarball) into this fork and re-apply every local fix on top of it. Use when updating or syncing to a new driver version, when scripts/check-local-fixes.sh reports a missing fix, or when an import has wiped the udev vendor entries or the kernel-compat guards.
---

# Realtek r8152 upstream sync

Bring the tree to a newer Realtek drop **without losing the fixes this fork
carries**. The drop overwrites `r8152.c`, `compatibility.h`, `Makefile`,
`50-usb-realtek-net.rules`, `ReadMe.txt` and `LICENSE` wholesale, so any fix that
lives only in those files disappears unless it is replayed.

Non-negotiable order: **orient → import → replay → reconcile → verify → PR.**
Never skip orientation; a fix you did not know about is a fix you will delete.

## 0. Orient

```sh
bash scripts/check-local-fixes.sh            # what we carry right now (exit 1 = already broken)
jq -r '.upstream.trackedRef, .upstream.upstreamFiles[]' local-fixes/fixes.json
git status --short; git log --oneline -5
```

If the check is red **before** you start, stop and fix that first: you cannot
tell your own damage apart from the import's otherwise.

## 1. Get the drop

Upstream is `wget/realtek-r8152-linux` (`vX.Y.Z` = vendor drop,
`vX.Y.Z.YYYYMMDD` = drop plus community fixes):

```sh
gh api repos/wget/realtek-r8152-linux/releases?per_page=10 \
  --jq '.[] | "\(.tag_name)\t\(.published_at)\t\(.tarball_url)"'
mkdir -p /tmp/drop && curl -sSL <tarball_url> | tar xz -C /tmp/drop --strip-components=1
```

If the user hands you a Realtek tarball or a directory, use that; the import
script takes either. Record which upstream ref you are moving to before you
start - everything below is reported against it.

## 2. Import

```sh
bash scripts/import-upstream.sh /tmp/drop <ref>     # clean tree required; commits nothing
```

It copies only `upstream.upstreamFiles`, shows the diffstat, then runs the fix
replay and the registry check. `git diff` afterwards must touch **only** those
vendor files. Anything else is a bug in the import, not a change to keep.

## 3. Replay the fixes

`scripts/apply-local-fixes.sh` prints `APPLIED`, `PRESENT`, `WOULD-FUZZ` or
`FAILED` per patch.

- `FAILED` is the only interesting one. It means upstream moved the surrounding
  code. Re-apply the change by hand using the fix's `why` + `anchors` in
  `fixes.json`, then regenerate the patch against a pristine drop so it carries
  the minimum context: `bash scripts/refresh-patches.sh <pristine-drop-dir>`.
- `(fuzz, check the placement)` is expected every few drops - the hunk landed but
  the context drifted. Open the file and confirm the change sits where `anchors`
  says it should before trusting it.
- Check whether upstream now carries the fix itself (`git log`, the release
  notes, or grep the new file for the fix's `expect` strings). If it does, say
  so in the PR and set the entry's `status` to `upstream-carried` - but keep the
  `expect` check.
- **Never delete a fix or weaken an `expect` string to make the check pass.**
  If a fix genuinely no longer applies (the code it patched is gone), state the
  evidence in the PR body and remove the entry in its own commit.

## 4. Reconcile the registry

- `upstream.trackedRef`, `trackedVersion`, `trackedDate`, `referenceDropName` in
  `local-fixes/fixes.json` now describe the new drop.
- `DRIVER_VERSION` at the top of `r8152.c` must match the imported version. If it
  does not, you imported the wrong tree.
- Refresh any patch whose context moved; add new entries for anything you had to
  re-apply by hand.

## 5. Verify

```sh
bash scripts/check-local-fixes.sh    # all registered changes present
bash scripts/build-driver.sh         # r8152.ko builds
git diff --stat                      # only vendor files + fixes/registry
```

A build failure right after an import is almost always a **dropped compat guard**
(see the table in `.github/instructions/r8152.instructions.md`). Fix it in the
same branch and register it if it is ours. If no kernel headers are available,
say so explicitly in the PR instead of claiming it builds.

## 6. Commit and PR

Two commits keep the next sync readable:

```sh
git add r8152.c compatibility.h Makefile 50-usb-realtek-net.rules ReadMe.txt LICENSE
git commit -m "Import version <new> (<upstream-ref>)"
git add local-fixes/ scripts/
git commit -m "Re-apply local fixes on top of <new>"
```

PR body, one line per registered fix id:

`replayed by patch` · `re-applied by hand (<why>)` · `now upstream (<evidence>)` ·
`needs a decision (<what>)`

then the tail of `build-driver.sh` output, then anything you deliberately left
alone.

## Hard rules

- Do not reformat vendor code, change tabs, or clean up unrelated lines - the
  next reviewer diffs against a 30 000-line vendor file.
- Do not "improve" a fix while replaying it; that is a separate change.
- Do not commit `*.o`, `*.ko`, `Module.symvers`, `modules.order`.
- New device entries go above `LABEL="usb_realtek_net_end"` in the rules file
  (see `.github/instructions/udev-rules.instructions.md`).
- If two registered fixes conflict with each other, or a fix cannot be placed
  with confidence, open the PR as a draft and ask - do not guess.

See [reference.md](reference.md) for patch anatomy, how to test a patch offline,
and how the CI workflows fit together.
