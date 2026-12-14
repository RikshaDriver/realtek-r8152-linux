# Repository instructions

This repository is **not written from scratch**: it carries Realtek's
out-of-tree `r8152` USB Ethernet driver and re-applies a small set of local
fixes every time a new vendor drop lands. Almost every task here is a *sync*
task, and a sync task is only correct if the local fixes survive it.

## Ownership of files

| Path | Who owns it | Rule |
| --- | --- | --- |
| `r8152.c`, `compatibility.h`, `Makefile`, `50-usb-realtek-net.rules`, `ReadMe.txt`, `LICENSE` | Realtek (the vendor drop) | Replace wholesale on import. Edit only inside a version guard or a registered fix. |
| `local-fixes/` | us | Registry + replayable patches. Never overwritten. |
| `scripts/` | us | The import / re-patch / build / check tooling. |
| `.github/` | us | Instructions, the `realtek-upstream-sync` agent and skill, CI. |

The authoritative list of what we carry is
[`local-fixes/fixes.json`](../local-fixes/fixes.json). Read it before editing
anything in the vendor files.

## Commands

```sh
bash scripts/check-local-fixes.sh          # is every registered fix still present?  (CI gate)
bash scripts/apply-local-fixes.sh          # put the missing ones back, idempotent
bash scripts/build-driver.sh               # compile r8152.ko (needs kernel headers)
bash scripts/import-upstream.sh <drop-dir> [ref]   # vendor drop in, fixes back on
bash scripts/refresh-patches.sh <drop-dir> [--check]  # rebuild/verify patches vs a pristine drop
```

There is no unit test suite. "It works" means: `check-local-fixes.sh` reports
every registered change present **and** `build-driver.sh` produces `r8152.ko`.

## The sync procedure

Use the `realtek-upstream-sync` skill (`.github/skills/realtek-upstream-sync/SKILL.md`)
whenever the task is "update to a new Realtek version", "sync with upstream", or
"check-local-fixes.sh is red". It defines the order of operations, what counts as
done, and how to report each fix.

## Hard rules

1. **Never drop a registered fix.** A patch that fails to apply means upstream
   moved the code, not that the fix is obsolete. Re-apply it by hand.
2. **Do not reformat vendor code.** Tabs, no re-wrapping, no brace or spacing
   changes, no drive-by cleanups. A sync diff of 3000 lines is fine; 3000 lines
   of *style* noise is not, because it makes the next sync impossible to review.
3. Match existing compat style: `#if LINUX_VERSION_CODE < KERNEL_VERSION(x,y,z)`
   with no spaces inside the version macro, and a `/* >= x.y: reason */` comment
   on the newest branch.
4. Only the files in `upstream.upstreamFiles` may be replaced wholesale.
   `local-fixes/`, `scripts/`, `.github/` and `.gitignore` are ours.
5. Keep `50-usb-realtek-net.rules` LF-only, no tabs, new vendors appended above
   `LABEL="usb_realtek_net_end"`.
6. Build artefacts (`*.o`, `*.ko`, `Module.symvers`, `modules.order`) stay out of
   the commit - `.gitignore` covers them; check `git status` before committing.
7. Update `local-fixes/fixes.json` (registry and `upstream.trackedRef`) in the
   same commit as the import, not later.

## Line endings

The repository stores LF. On Windows `core.autocrlf` may check the tree out as
CRLF; that is fine for `git apply` (patches are applied with
`--ignore-space-change`), but do not commit CRLF into `.sh`, `.json`, `.md` or
workflow files.

## Report style for a sync pull request

State, per fix id in `fixes.json`: `replayed by patch` / `re-applied by hand
(reason)` / `now carried by upstream (evidence)` / `needs a decision (what)`.
Then paste the tail of `build-driver.sh` output. Keep it factual and short.
