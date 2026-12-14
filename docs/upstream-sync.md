# Keeping the fork patched across Realtek drops

## What this fork actually carries (measured, 2026-12-14)

Compared against the pristine upstream drop `realtek-r8152-linux-2.20.1.20250814`
(the tag pinned in `local-fixes/fixes.json`):

| File | Difference | What it is |
| --- | --- | --- |
| `r8152.c` | +9 lines, 2 hunks | `strlcpy()` fallback for kernels < 4.3.0 in `rtl8152_get_drvinfo()` and `rtltool_ioctl()` |
| `50-usb-realtek-net.rules` | +3 lines | ASUS `0b05:1976` needs the `REALTEK_MODE1` configuration switch |
| `compatibility.h`, `Makefile`, `ReadMe.txt`, `LICENSE` | identical | the size difference is only CRLF in the Windows working copy |

Everything else that makes this driver build on a 6.x kernel (`KERNEL_VERSION(6,4,10)`,
`(6,9,0)`, the three-way `dev_set_mac_address()` guard for 6.16) came in *with*
the upstream drop - which is exactly the problem: it arrives with one drop and can
leave with the next. Those four changes are registered in
[`local-fixes/fixes.json`](../local-fixes/fixes.json), and CI fails if any of them
disappears.

Upstream moves: releases newer than the pinned `v2.20.1.20250814` are
`v2.21.4` (2025-11-28), `v2.21.4.20260427` (2026-04-27), `v2.22.1` and
`v2.22.1.20261021` (both 2026-10-21) - so this fork is four releases behind today.

## The parts

| File | Role |
| --- | --- |
| `local-fixes/fixes.json` | the contract: what we carry, why, and how to prove it survived |
| `local-fixes/patches/*.patch` | replayable diffs for the two fixes we own |
| `scripts/import-upstream.sh` | vendor drop in (only vendor-owned files), fixes back on |
| `scripts/apply-local-fixes.sh` | idempotent replay: `PRESENT` / `APPLIED` / `WOULD-FUZZ` / `FAILED` |
| `scripts/check-local-fixes.sh` | the gate: is every registered change still in the tree? |
| `scripts/build-driver.sh` | does `r8152.ko` compile against available headers? |
| `scripts/refresh-patches.sh` | rebuild the patches from a pristine drop (1 line of context, the narrowest that still works) |
| `.github/agents/realtek-upstream-sync.agent.md` | Copilot custom agent: the persona and hard rules |
| `.github/skills/realtek-upstream-sync/SKILL.md` | the procedure the agent follows (+ `reference.md`) |
| `.github/instructions/*.instructions.md` | path-scoped rules for `r8152.c` and the udev file |
| `.github/workflows/upstream-release-watch.yml` | daily: detect a new drop, open the issue, assign Copilot |
| `.github/workflows/copilot-setup-steps.yml` | gives the agent kernel headers so it can build |
| `.github/workflows/ci.yml` | registry check + udev lint + build on 22.04 and 24.04 |

## The loop

```
 cron 03:17 UTC                            your repo
      │  gh api repos/wget/realtek-r8152-linux/releases
      │  newest tag  vs  upstream.trackedRef        ┌────────────────────────┐
      ├─ not newer ────────────────────────────────►│ summary row, no issue  │
      └─ newer ──► issue "Sync r8152 driver to vX"  └────────────────────────┘
                     assignee copilot-swe-agent[bot]
                     agent_assignment.custom_agent
                     = realtek-upstream-sync
                                │
                                ▼
                  reads AGENTS.md / copilot-instructions.md
                  follows .github/skills/realtek-upstream-sync
                  import → replay fixes → reconcile → verify
                                │
                                ▼
                  branch sync/r8152-<ref>  →  pull request
                     2 commits: import, then fixes/registry
                                │
                                ▼
                  ci.yml: check-local-fixes + build × 2 kernels
                                │
                  you review 12 lines of intent, not 3000 of noise
```

## One sync by hand (the same steps the agent takes)

```sh
# 0. what do we carry right now?
bash scripts/check-local-fixes.sh

# 1. fetch the drop
url=$(gh api repos/wget/realtek-r8152-linux/releases/latest --jq .tarball_url)
mkdir -p /tmp/drop && curl -sSL "$url" | tar xz -C /tmp/drop --strip-components=1

# 2. import + replay + check (needs a clean tree; commits nothing)
bash scripts/import-upstream.sh /tmp/drop v2.22.1.20261021

# 3. verify
bash scripts/build-driver.sh
git diff --stat          # only vendor files + local-fixes/

# 4. record and commit
#    local-fixes/fixes.json -> upstream.trackedRef
git add r8152.c compatibility.h Makefile 50-usb-realtek-net.rules ReadMe.txt LICENSE
git commit -m "Import version v2.22.1 (v2.22.1.20261021)"
git add local-fixes/
git commit -m "Re-apply local fixes on top of v2.22.1"
```

## What the next sync will look like (measured on v2.22.1)

Upstream `master` is `48b2c25` (tag `v2.22.1.20261021`, `r8152.c` says
`v2.22.1 (2026-06-03)`), four releases ahead of the `v2.20.1.20250814` this fork
pins. The loop was run end to end against it in a scratch tree:

- Upstream carries **neither** fix: 0 occurrences of `strlcpy` in `r8152.c`, and
  the ASUS rule that #46 got merged was deleted again by upstream's own
  `328eb09 "Import version 2.22.1"` (-3 lines).
- `r8152.c` itself moves ~6,600 lines (`+5900 / -767`).
- Patch 0001 hunk 1 lands with a +4808 line offset; hunk 2 needs `patch --fuzz`
  because upstream turned the line below it into `ret = pla_ocp_read(...)`.
  Patch 0002 applies cleanly.
- Registry: `2/4` on the pristine drop, `4/4` after the replay. Then the build is
  the only thing left to trust.
- Upstream's own 6.16 `dev_set_mac_address()` guard survived but was refactored
  (variable `ss`, `(struct sockaddr *)` casts), which is why that registry entry
  matches the `KERNEL_VERSION(6,16,0)` guard and not the cast.

## Turn it on

1. **Settings → Copilot → Coding agent**: enabled for this repository, allowed to
   create pull requests. Without this the watch workflow still opens the issue,
   just unassigned (it warns instead of failing).
2. Merge this branch to the default branch: the custom agent, the instructions
   files and `copilot-setup-steps.yml` are only read from the default branch.
3. The `upstream-sync` label is created by the workflow on first use.
4. Optional, run it now: **Actions → Upstream release watch → Run workflow**
   (tick *dry run* first; `force_ref` lets you point at one specific tag).

Caveats worth knowing:

- `agent_assignment` (selecting the custom agent at assignment time) is **public
  preview**; the workflow falls back to a plain `copilot` assignment, which starts
  the default agent - the issue body still points it at the skill.
- GitHub's own scheduled-agent feature (*Copilot automations*) requires a private
  or internal repository, which is why this uses a cron workflow + issue instead.
- `.gitattributes` pins `eol=lf`. An import copies LF files out of the drop, so on
  a `core.autocrlf=true` checkout every import leaves the content-identical vendor
  files showing as modified. Normalise the working tree once after this lands:
  `git rm --cached -r . && git reset --hard`.
- No GitHub-hosted runner has pre-4.3 kernel headers, so CI compiles the
  `#else` branch of the `strlcpy` guard only. Test that branch in a RHEL/CentOS 7
  container (`yum install kernel-devel`) if you care about those kernels.
- The agent can pick the skill automatically or not; the custom agent's prompt
  makes it read `SKILL.md` explicitly, which is the reliable path.

## Alternative triggers

| Want | Do |
| --- | --- |
| start it from your laptop | `gh agent-task create "Sync r8152 to v2.22.1" --repo <owner>/<repo>` (GitHub CLI ≥ 2.80, needs a user-to-server token, preview) |
| keep the cron but run the agent inside Actions | GitHub Agentic Workflows: `gh aw add` a `.github/workflows/*.md` source with `engine: copilot`, `tools.bash: ["*"]`, `safe-outputs: create-pull-request`, then `gh aw compile` |
| open a sync issue with no automation | run the watch workflow manually with *dry run* off |
