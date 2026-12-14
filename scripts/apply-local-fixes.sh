#!/usr/bin/env bash
# Re-apply this fork's local fixes (local-fixes/patches/*.patch) on top of a
# freshly imported Realtek vendor drop. Idempotent: a fix that is already in the
# tree is skipped, so it is safe to run after every import or merge.
#
#   ./scripts/apply-local-fixes.sh              # apply what is missing
#   ./scripts/apply-local-fixes.sh --dry-run    # report only
#   ./scripts/apply-local-fixes.sh --force      # ignore "already applied"
#
# How "already applied" is decided: git apply --reverse --check first, then a
# reversed patch --dry-run with fuzz, because a fix that had to be placed with
# fuzz no longer matches the patch's own context. The registry check at the end
# is the authority - a patch reporting FAILED while the registry says OK means
# the context is stale, so refresh it:
#
#   ./scripts/refresh-patches.sh <pristine-drop-dir>
#
# exit 0  every registered change present
# exit 1  something registered is missing, or a patch could not be placed
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
dry=0 force=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry=1 ;;
    --force)   force=1 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 64 ;;
  esac
done

have() { command -v "$1" >/dev/null 2>&1; }

already_applied() {  # $1 = patch
  git apply --reverse --check --ignore-space-change -- "$1" 2>/dev/null && return 0
  have patch && patch -R -p1 --dry-run --fuzz=3 < "$1" >/dev/null 2>&1 && return 0
  return 1
}

fits_cleanly() {     # $1 = patch
  git apply --check --ignore-space-change -- "$1" 2>/dev/null
}

fits_with_fuzz() {   # $1 = patch
  have patch && patch -p1 --dry-run --forward --fuzz=3 < "$1" >/dev/null 2>&1
}

shopt -s nullglob
patches=(local-fixes/patches/*.patch)
[ ${#patches[@]} -gt 0 ] || { echo "no patches in local-fixes/patches/"; ./scripts/check-local-fixes.sh; exit $?; }

applied=0 present=0 failed=0 failed_list=""
for p in $(printf '%s\n' "${patches[@]}" | sort); do
  name="$(basename "$p")"

  if [ "$force" -eq 0 ] && already_applied "$p"; then
    printf '  %-10s %s\n' PRESENT "$name"; present=$((present+1)); continue
  fi

  if fits_cleanly "$p"; then
    if [ "$dry" -eq 1 ]; then printf '  %-10s %s\n' WOULD-APPLY "$name"
    else git apply --ignore-space-change --whitespace=nowarn -- "$p" \
           && printf '  %-10s %s\n' APPLIED "$name"; fi
    applied=$((applied+1)); continue
  fi

  # Context drifted: patch(1) tolerates offsets and up to 3 lines of fuzz.
  # No backups: a fuzz-placed hunk otherwise leaves <file>.orig behind.
  if fits_with_fuzz "$p"; then
    if [ "$dry" -eq 1 ]; then printf '  %-10s %s\n' WOULD-FUZZ "$name"
    else
      patch -p1 --forward --fuzz=3 --no-backup-if-mismatch < "$p" >/dev/null \
        && printf '  %-10s %s  (fuzz, check the placement)\n' APPLIED "$name"
      find . -maxdepth 1 \( -name '*.orig' -o -name '*.rej' \) -delete
    fi
    applied=$((applied+1)); continue
  fi

  printf '  %-10s %s\n' FAILED "$name"
  failed=$((failed+1)); failed_list="$failed_list $name"
done

echo "summary: $applied to apply, $present already present, $failed failed"
if [ "$failed" -gt 0 ]; then
  cat >&2 <<EOF
$failed patch(es) did not fit:$failed_list
Two possibilities:
  a) upstream moved the code  -> re-apply the change by hand using that fix's
     'why' and 'anchors' in local-fixes/fixes.json
  b) the fix is in fact present and only the patch context is stale (it was
     placed with fuzz before)  -> regenerate against a pristine drop:
     ./scripts/refresh-patches.sh <pristine-drop-dir>
The registry check below decides which one it is.
EOF
fi

[ "$dry" -eq 1 ] && exit 0
./scripts/check-local-fixes.sh || exit 1
[ "$failed" -eq 0 ]
