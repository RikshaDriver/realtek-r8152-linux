#!/usr/bin/env bash
# Import a newer Realtek r8152 vendor drop into this fork, then re-apply the
# local fixes registered in local-fixes/fixes.json.
#
#   ./scripts/import-upstream.sh <drop-dir-or-tarball> [<upstream-ref>]
#   ./scripts/import-upstream.sh ~/Downloads/realtek-r8152-linux-2.22.1.20261021 v2.22.1.20261021
#   ./scripts/import-upstream.sh --dry-run /path/to/drop v2.22.1
#
# Only the files listed under upstream.upstreamFiles in local-fixes/fixes.json
# are overwritten, so scripts/, local-fixes/ and .github/ always survive.
# Nothing is committed: the import is left in the working tree for review.
#
# exit 0  import done, every local fix re-applied and verified
# exit 1  a local fix needs a human decision
# exit 2  bad arguments / dirty tree / drop not found
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
REGISTRY="local-fixes/fixes.json"
dry=0
if [ "${1:-}" = "--dry-run" ]; then dry=1; shift; fi
SRC="${1:-}"; REF="${2:-}"
[ -n "$SRC" ] || { echo "usage: $(basename "$0") [--dry-run] <drop-dir|drop.tar.gz> [upstream-ref]" >&2; exit 2; }

# --- preflight ---------------------------------------------------------------
git rev-parse --git-dir >/dev/null 2>&1 || { echo "error: not a git repository" >&2; exit 2; }
if [ -n "$(git status --porcelain)" ]; then
  echo "error: working tree is not clean; commit or stash first" >&2
  git status --short >&2
  exit 2
fi

TMP=""
case "$SRC" in
  *.tar.gz|*.tgz)
    TMP="$(mktemp -d)"; tar xzf "$SRC" -C "$TMP" || { echo "error: cannot extract $SRC" >&2; exit 2; }
    ;;
  *) TMP="$SRC" ;;
esac
if [ ! -f "$TMP/r8152.c" ]; then
  nested="$(find "$TMP" -maxdepth 2 -name r8152.c -print -quit 2>/dev/null || true)"
  [ -n "$nested" ] || { echo "error: no r8152.c under $SRC" >&2; exit 2; }
  TMP="$(dirname "$nested")"
fi

# --- what are we importing --------------------------------------------------
newver="$(sed -n 's/^#define DRIVER_VERSION[[:space:]]*"\(v[0-9.]*\)".*/\1/p' "$TMP/r8152.c" | head -1)"
oldver="$(sed -n 's/^#define DRIVER_VERSION[[:space:]]*"\(v[0-9.]*\)".*/\1/p' r8152.c | head -1)"
echo "current tree : ${oldver:-?}"
echo "incoming drop: ${newver:-?}   from $TMP"

files="$(python3 -c 'import json,sys;print(" ".join(json.load(open(sys.argv[1]))["upstream"]["upstreamFiles"]))' "$REGISTRY" 2>/dev/null)"
[ -n "$files" ] || files="r8152.c compatibility.h Makefile 50-usb-realtek-net.rules ReadMe.txt LICENSE"

# --- copy the vendor-owned files -------------------------------------------
for f in $files; do
  if [ ! -f "$TMP/$f" ]; then echo "  SKIP      $f (not in the drop)"; continue; fi
  if [ "$dry" -eq 1 ]; then echo "  WOULD     $f"; continue; fi
  cp "$TMP/$f" "$f"
  if git diff --quiet -- "$f"; then echo "  UNCHANGED $f"; else echo "  UPDATED   $f"; fi
done
[ -n "$TMP" ] && [ "$TMP" != "$SRC" ] && rm -rf "$TMP"
[ "$dry" -eq 1 ] && exit 0

echo
echo "import diffstat:"
git diff --stat

# --- re-apply the local fixes ----------------------------------------------
echo
echo "re-applying local fixes:"
rc=0
./scripts/apply-local-fixes.sh || rc=1

echo
echo "registry check:"
./scripts/check-local-fixes.sh || rc=1

cat <<EOF

next steps
  1. read 'git diff' - the import must touch nothing outside: $files
  2. build it:  ./scripts/build-driver.sh
  3. record the new upstream ref in $REGISTRY -> upstream.trackedRef
  4. commit:
       git add -A && git commit -m "Import version ${newver:-?}${REF:+ ($REF)}" \\
         -m "Re-applied the local fixes registered in local-fixes/fixes.json."
  5. push and open a PR so CI verifies the build.
EOF
exit $rc
