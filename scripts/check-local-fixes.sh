#!/usr/bin/env bash
# Verify that every change listed in local-fixes/fixes.json is still present in
# this working tree. Run it before committing an upstream import and in CI.
#
#   ./scripts/check-local-fixes.sh            # human readable
#   ./scripts/check-local-fixes.sh --json     # machine readable
#
# exit 0  every registered change is present
# exit 1  at least one change is missing (do not merge the import)
# exit 2  the registry could not be read
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
REGISTRY="local-fixes/fixes.json"
MODE="${1:-}"
[ -f "$REGISTRY" ] || { echo "error: $REGISTRY not found" >&2; exit 2; }

# First interpreter that actually runs (Windows ships a python3 stub that only
# prints "Python was not found").
PY=""
for cand in python3 python; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c 'pass' >/dev/null 2>&1; then PY="$cand"; break; fi
done
if [ -n "$PY" ]; then
  "$PY" - "$REGISTRY" "$MODE" <<'PYEOF'
import json, sys

path, mode = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else "")
try:
    with open(path, encoding="utf-8") as fh:
        reg = json.load(fh)
except Exception as exc:                                   # unreadable registry
    print("error: cannot read %s: %s" % (path, exc))
    sys.exit(2)

cache = {}
def body(name):
    if name not in cache:
        try:
            with open(name, encoding="utf-8", errors="replace") as fh:
                cache[name] = fh.read()
        except OSError:
            cache[name] = None
    return cache[name]

rows, missing_total = [], 0
for fix in reg.get("fixes", []):
    missing = []
    for want in fix.get("expect", []):
        text = body(want["file"])
        need = int(want.get("minCount", 1))
        target = want["file"]
        if text is None:
            missing.append("%s: file not found" % target)
            continue
        found = text.count(want["contains"])
        if found < need:
            missing.append("%s: found %d x %r, need %d"
                           % (target, found, want["contains"][:70], need))
    ok = not missing
    missing_total += 0 if ok else 1
    rows.append((fix["id"], fix.get("status", "unknown"), ok, missing))

tracked = reg.get("upstream", {}).get("trackedRef", "?")
if mode == "--json":
    print(json.dumps({
        "trackedRef": tracked,
        "total": len(rows),
        "missing": [r[0] for r in rows if not r[2]],
        "fixes": [{"id": r[0], "status": r[1], "present": r[2], "missing": r[3]}
                  for r in rows],
    }, indent=2))
else:
    print("local-fix registry: %d entries, upstream ref %s" % (len(rows), tracked))
    for fid, status, ok, miss in rows:
        print("  %-8s %-38s %s" % ("OK" if ok else "MISSING", fid, status))
        for line in miss:
            print("            -> %s" % line)
    print("%d/%d registered changes present" % (len(rows) - missing_total, len(rows)))

sys.exit(1 if missing_total else 0)
PYEOF
  exit $?
fi

# No python available: fall back to a reverse-apply test on the patches alone.
echo "warning: python3 not found; checking patches only, not the full registry" >&2
rc=0
for p in local-fixes/patches/*.patch; do
  [ -e "$p" ] || continue
  if git apply --reverse --check --ignore-space-change "$p" 2>/dev/null; then
    echo "  OK       $p (applied)"
  elif git apply --check --ignore-space-change "$p" 2>/dev/null; then
    echo "  MISSING  $p (not applied)"; rc=1
  else
    echo "  UNKNOWN  $p (context drifted, verify by hand)"; rc=1
  fi
done
exit $rc
