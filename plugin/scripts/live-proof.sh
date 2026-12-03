#!/usr/bin/env bash
# Usage: live-proof.sh <spec> <live dir>
#
# Checks the proof of a spec's live check: for each path `- L<n> — …` under
# "### Live check", the report `<live dir>/report.md` has a `- L<n> ✓` line and
# `<live dir>/L<n>.png` exists, not older than the author date of HEAD (a rebase
# keeps the author date, so the proof survives it). Run it from the feature's repo.
#
# Prints each failing path: a ✗ line verbatim, or the path with what is missing
# (not walked, no screenshot, stale). Exit 0: every path is proven (or the live
# check is `none`). Exit 1: a path isn't proven. Exit 2: bad usage.

set -u

[ $# -eq 2 ] || { echo "usage: live-proof.sh <spec> <live dir>" >&2; exit 2; }
SPEC=$1
LIVE=$2
[ -f "$SPEC" ] || { echo "spec not found: $SPEC" >&2; exit 2; }

# The IDs (L1, L2…) of the paths listed under "### Live check".
ids=$(awk '
  /^#{1,3} / { in_live = ($0 ~ /^### Live check/) }
  in_live && match($0, /^- L[0-9]+ /) { print substr($0, 3, RLENGTH - 3) }
' "$SPEC")
[ -n "$ids" ] || exit 0

HEAD_DATE=$(git log -1 --format=%at HEAD 2>/dev/null) || { echo "no commit to date the proof against" >&2; exit 2; }

mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }

failed=0
for id in $ids; do
  line=$(grep -m1 -- "^- $id " "$LIVE/report.md" 2>/dev/null || true)
  case "$line" in
    "- $id ✓"*)
      if [ ! -f "$LIVE/$id.png" ]; then
        echo "$id — no screenshot ($LIVE/$id.png)"
        failed=1
      elif [ "$(mtime "$LIVE/$id.png")" -lt "$HEAD_DATE" ]; then
        echo "$id — screenshot stale: older than the last commit"
        failed=1
      fi
      ;;
    "") echo "$id — not walked: no line in the report"; failed=1 ;;
    *) echo "$line"; failed=1 ;;
  esac
done

exit $failed
