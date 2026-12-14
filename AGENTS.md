# AGENTS.md

Working agreement for any AI agent (Copilot, Claude, Codex, human) in this
repository. It is deliberately short; the long form lives in
`.github/copilot-instructions.md` and `.github/skills/realtek-upstream-sync/`.

## What this repo is

Realtek's out-of-tree `r8152` / `r8153` USB Ethernet driver, plus the small set
of local fixes we carry on top of each vendor drop. Upstream mirror of the drops:
[`wget/realtek-r8152-linux`](https://github.com/wget/realtek-r8152-linux)
(tags `vX.Y.Z` = vendor drop, `vX.Y.Z.YYYYMMDD` = drop + community fixes).

Everything we carry is registered in **`local-fixes/fixes.json`**. That file is
the contract: if a change is not in it, the next import will silently delete it.

## Commands

```sh
bash scripts/check-local-fixes.sh              # every registered fix still present? (exit 1 = no)
bash scripts/apply-local-fixes.sh [--dry-run]  # replay the missing ones, idempotent
bash scripts/build-driver.sh                   # compile r8152.ko against available kernel headers
bash scripts/import-upstream.sh <drop> [ref]   # vendor drop in + fixes back on
bash scripts/refresh-patches.sh <drop> [--check]  # rebuild/verify the patches against a pristine drop
```

Definition of done for any change to the vendor files:

1. `scripts/check-local-fixes.sh` exits 0.
2. `scripts/build-driver.sh` produces `r8152.ko`.
3. `git diff` touches only the files the vendor owns, plus the fixes/registry.

## Invariants

- `r8152.c`, `compatibility.h`, `Makefile`, `50-usb-realtek-net.rules`,
  `ReadMe.txt`, `LICENSE` are vendor-owned: replace wholesale on import, edit
  only inside a registered fix or version guard.
- Never reformat vendor code. Tabs stay. No drive-by cleanups.
- LF everywhere, in the repo and in the checkout (`.gitattributes` pins
  `eol=lf`). Do not re-introduce CRLF when copying vendor files in.
- Compat guards use `#if LINUX_VERSION_CODE < KERNEL_VERSION(x,y,z)`, matching
  the style already in `r8152.c`.
- `local-fixes/`, `scripts/`, `.github/`, `.gitignore` are ours - never
  overwritten by an import.
- New device support in `50-usb-realtek-net.rules` goes above
  `LABEL="usb_realtek_net_end"`, LF only, no tabs.
- No build artefacts in commits (`*.o`, `*.ko`, `Module.symvers`, `modules.order`).

## When the task is a version sync

Follow `.github/skills/realtek-upstream-sync/SKILL.md` (or use the
`realtek-upstream-sync` custom agent). Do not improvise the order: orient from
the registry → import → replay fixes → reconcile registry → verify → PR.
