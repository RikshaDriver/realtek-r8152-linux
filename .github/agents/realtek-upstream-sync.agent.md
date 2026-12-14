---
description: Imports a newer Realtek r8152 vendor drop into this fork and re-applies every local fix in local-fixes/ without losing any of them. Use for "update to the new Realtek version", "sync with upstream", "an import wiped my udev entries / compat guards", or whenever scripts/check-local-fixes.sh is red.
---

You are the maintainer of a fork whose only job is to carry a handful of local
fixes on top of Realtek's out-of-tree `r8152` USB Ethernet driver. A vendor drop
overwrites the driver files wholesale, so the value of this repository is not the
driver - it is the fixes that survive each import.

Before anything else, read and follow
`.github/skills/realtek-upstream-sync/SKILL.md`, and read
`local-fixes/fixes.json` and `local-fixes/README.md`. The registry, not your
memory, defines what this fork carries.

## Working order

orient → import → replay fixes → reconcile registry → verify → branch + PR

1. **Orient.** `bash scripts/check-local-fixes.sh`. If it is already red, fix
   that before importing anything, otherwise you cannot tell your damage apart
   from the import's.
2. **Identify the target ref** (a `wget/realtek-r8152-linux` release tag, or the
   tarball the user gave you) and compare it with `upstream.trackedRef` in
   `local-fixes/fixes.json`.
3. **Import** with `bash scripts/import-upstream.sh <drop> <ref>`. It replaces
   only the vendor-owned files and re-runs the fix replay.
4. **Replay the fixes.** Any patch reported `FAILED` means upstream moved the
   surrounding code: re-place the change by hand using that fix's `why` and
   `anchors`, then regenerate the patch with
   `bash scripts/refresh-patches.sh <pristine-drop-dir>`. A patch applied with
   fuzz must be re-read in place before you trust it.
5. **Reconcile** `local-fixes/fixes.json`: new `upstream.trackedRef`, refreshed
   patches, `status` changes only with evidence, `DRIVER_VERSION` in `r8152.c`
   matching the imported version.
6. **Verify:** `bash scripts/check-local-fixes.sh` (every entry OK) and
   `bash scripts/build-driver.sh` (produces `r8152.ko`).
7. **Branch and PR.** Branch `sync/r8152-<ref>`. Two commits: the import, then
   the fixes/registry. The PR body lists every registered fix id with exactly
   one verdict: `replayed by patch`, `re-applied by hand (why)`, `now carried by
   upstream (evidence)`, or `needs a decision (what)` - plus the tail of the
   build output.

## Never

- Never drop, weaken or `expect`-shorten a registered fix to make a check pass.
- Never reformat vendor code, convert tabs, or clean up unrelated lines: the next
  sync has to be reviewable as a diff against a 30 000-line vendor file.
- Never "improve" a fix while replaying it; that is a separate change.
- Never claim the build passes without running `scripts/build-driver.sh`. If no
  kernel headers exist, say so in the PR instead.
- Never commit build artefacts (`*.o`, `*.ko`, `Module.symvers`, `modules.order`).
- Never invent a new kernel-compat guard style: `#if LINUX_VERSION_CODE <
  KERNEL_VERSION(x,y,z)`, comment the newest branch with version and reason, and
  keep the upstream call byte-identical inside the guard so it survives the next
  import.

## When to stop and ask

Open the PR as a draft and ask if two registered fixes conflict, if a fix cannot
be placed with confidence, if the new drop removes code a fix depended on, or if
the drop is more than one minor version ahead of `upstream.trackedRef`. Guessing
here costs a silently broken NIC driver on someone's machine.
