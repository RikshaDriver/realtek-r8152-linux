# Local fixes

Everything in this directory is **yours**, not Realtek's. Every new vendor drop
replaces `r8152.c`, `compatibility.h`, `Makefile`, `50-usb-realtek-net.rules`,
`ReadMe.txt` and `LICENSE` wholesale, so any fix that lives only in those files
is silently lost on the next import. This directory is the record of what has to
come back.

```
local-fixes/
  fixes.json                 registry: what the fixes are, why they exist, how to prove they are there
  patches/000?-*.patch       machine-replayable diffs, applied by scripts/apply-local-fixes.sh
```

| Script | What it answers |
| --- | --- |
| [`scripts/check-local-fixes.sh`](../scripts/check-local-fixes.sh) | *Are all my fixes still in the tree?* (CI runs this) |
| [`scripts/apply-local-fixes.sh`](../scripts/apply-local-fixes.sh) | *Put the missing ones back.* Idempotent. |
| [`scripts/import-upstream.sh`](../scripts/import-upstream.sh) | *Take a new vendor drop, then re-apply and check.* |
| [`scripts/build-driver.sh`](../scripts/build-driver.sh) | *Does r8152.ko still compile?* |
| [`scripts/refresh-patches.sh`](../scripts/refresh-patches.sh) | *Rebuild the patches against a pristine drop* (narrowest context, so they age better). |

The Copilot agent follows
[`.github/skills/realtek-upstream-sync/SKILL.md`](../.github/skills/realtek-upstream-sync/SKILL.md),
which is the same procedure with the judgement calls spelled out.

## What is currently carried

| id | kind | status | replayable |
| --- | --- | --- | --- |
| `strlcpy-pre-4.3-compat` | build compat (< 4.3.0 kernels) | local only | patch 0001 |
| `asus-0b05-1976-udev` | device support (udev) | local, also upstream PR #46 | patch 0002 |
| `dev-set-mac-address-6-16-compat` | build compat (>= 6.16 kernels) | arrives with upstream | guard listed |
| `kernel-6-4-10-6-9-compat-guards` | build compat (>= 6.4.10 kernels) | arrives with upstream | guard listed |

The last two are **regression guards**: they normally come in with the drop, but
if a drop reverts them the check fails and the import has to fix them too.

## Adding a fix you made by hand

1. Make the change in the source file and build it (`./scripts/build-driver.sh`).
2. If it is a small, self-contained edit, record it as a patch:

   ```sh
   git diff -- r8152.c > local-fixes/patches/0003-my-fix.patch
   # then delete nothing: add the # comment header by hand (see 0001 for the shape)
   ```

   Big or scattered fixes can stay patch-less — the registry check is what
   guarantees they survive, the patch is only a convenience for replay.
3. Add an entry to the `fixes` array in [`fixes.json`](fixes.json):

   - `id`, `title`, `file`, `kind`, `status`, `why` — the human/agent context.
   - `anchors` — stable landmarks to re-find the spot when upstream moves code.
   - `expect[]` — literal strings (`contains`) that must exist in the tree, with
     `minCount`. Keep them short and semantic; do not include line numbers.
4. `./scripts/check-local-fixes.sh` must print `OK` for the new id, and
   `./scripts/apply-local-fixes.sh` must still say `PRESENT`.

## Patch ground rules

- One fix per patch, named `NNNN-short-slug.patch`, ordered by number.
- Diff against the vendor file only (`git diff -- <file>`), no reformatting, no
  whitespace churn: the smaller the hunk, the longer it survives upstream moves.
- Match the file's existing style — tabs, `KERNEL_VERSION(x,y,z)` with no space
  after commas, guard comments like `/* >= 6.16: ... API change */`.
- Upstreamable fixes get an `upstreamIssue` link so a future sync can drop the
  patch once Realtek or `wget/realtek-r8152-linux` carries it.
- Patches are applied with `git apply --ignore-space-change`, falling back to
  `patch -p1 --fuzz=3`. A `FAILED` result is not an error in the fix — it means
  upstream moved the code and a human/agent has to re-place it.
