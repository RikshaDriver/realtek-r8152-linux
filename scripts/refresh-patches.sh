#!/usr/bin/env bash
# Regenerate the fix patches from a pristine upstream drop.
#
#   ./scripts/refresh-patches.sh <pristine-drop-dir>     # rewrite the patches
#   ./scripts/refresh-patches.sh --check <pristine-drop-dir>   # report only
#
# Each patch declares the file it belongs to in its '# file:' comment, so the
# script knows what to diff. The comment header is preserved; only the diff body
# is rebuilt, always with 1 line of context: context lines are what break when
# upstream moves code, so the patches are kept as narrow as git allows.
#
# exit 0  every patch regenerated (or verified)
# exit 1  a patch could not be regenerated, or --check found drift
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
check=0
if [ "${1:-}" = "--check" ]; then check=1; shift; fi
SRC="${1:-}"
[ -n "$SRC" ] || { echo "usage: $(basename "$0") [--check] <pristine-drop-dir>" >&2; exit 2; }
[ -f "$SRC/r8152.c" ] || { echo "error: $SRC does not look like an unpacked drop (no r8152.c)" >&2; exit 2; }

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
rc=0

for p in local-fixes/patches/*.patch; do
  [ -e "$p" ] || { echo "no patches in local-fixes/patches/"; exit 0; }
  name="$(basename "$p")"
  file="$(sed -n 's/^# file:[[:space:]]*//p' "$p" | head -1)"
  [ -n "$file" ] || { echo "  SKIP      $name (no '# file:' header)"; continue; }
  [ -f "$SRC/$file" ] || { echo "  SKIP      $name (no $file in the drop)"; continue; }

  # rebuild the diff with the minimum context, paths normalised to a/ b/
  git diff --no-index --unified=1 --src-prefix=a/ --dst-prefix=b/ "$SRC/$file" "./$file" > "$tmp/raw.diff" 2>/dev/null
  if [ ! -s "$tmp/raw.diff" ]; then
    echo "  CLEAN     $name ($file already matches the drop - is the fix gone?)"
    rc=1; continue
  fi
  {
    grep '^#' "$p"
    sed -E -e '1s|^.*|diff --git a/'"$file"' b/'"$file"'|' \
           -e '/^index /d' \
           -e 's|^--- .*|--- a/'"$file"'|' \
           -e 's|^\+\+\+ .*|+++ b/'"$file"'|' "$tmp/raw.diff"
  } > "$tmp/$name"

  if [ "$check" -eq 1 ]; then
    if cmp -s "$tmp/$name" "$p"; then echo "  OK        $name"; else echo "  DRIFT     $name (rerun without --check)"; rc=1; fi
    continue
  fi
  if cmp -s "$tmp/$name" "$p"; then
    echo "  OK        $name (unchanged)"
  else
    cp "$tmp/$name" "$p"; echo "  REBUILT   $name"
  fi
done

# every refreshed patch must replay onto the pristine drop and reverse out of
# this tree
for p in local-fixes/patches/*.patch; do
  [ -e "$p" ] || continue
  name="$(basename "$p")"; file="$(sed -n 's/^# file:[[:space:]]*//p' "$p" | head -1)"
  [ -n "$file" ] && [ -f "$SRC/$file" ] || continue
  cp "$SRC/$file" "$tmp/$file"
  ( cd "$tmp" && git apply -p1 --ignore-space-change -- "$name" ) 2>/dev/null \
    && echo "  REPLAYS   $name onto the drop" \
    || { echo "  BROKEN    $name does not apply to the drop"; rc=1; }
  git apply --reverse --check --ignore-space-change -- "$p" 2>/dev/null \
    && echo "  REVERSES  $name out of this tree" \
    || { echo "  BROKEN    $name does not reverse out of this tree"; rc=1; }
done

[ "$rc" -eq 0 ] && ./scripts/check-local-fixes.sh
exit $rc
