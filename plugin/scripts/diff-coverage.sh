#!/usr/bin/env bash
# Usage: diff-coverage.sh <base> <lcov file>... [-- <excluded file>...]
#
# Lists the lines a branch adds or changes since <base> (up to HEAD, committed
# only) that no test runs, from the lcov reports of its coverage commands. lcov
# is the format every common coverage tool writes (jest, vitest, c8, node --test,
# coverage.py, cargo llvm-cov…).
#
# - A changed line with a count of 0 in every report: not run.
# - The reports decide which files count: a file no report has is left out. The
#   project's coverage config lists its logic files (jest `collectCoverageFrom`,
#   vitest `coverage.include`…), so that one no test loads still appears, with
#   zero counts, and keeps out what only renders (components) or holds no code.
# - Lines with no count (blank, comment, type) are ignored.
# - Excluded files (the red files) are left out: they are the tests.
#
# A relative source path of a report resolves against the parent of the report's
# folder (`<app>/coverage/lcov.info` → `<app>/`), then its folder, then the repo
# root: the first that exists.
#
# Prints `path:line` or `path:first-last` per stretch of lines no test runs,
# repo-relative. Exit 0: nothing to print. Exit 1: lines listed. Exit 2: bad
# usage, a missing report or a bad base.

set -u

usage() { echo "usage: diff-coverage.sh <base> <lcov file>... [-- <excluded file>...]" >&2; exit 2; }

[ $# -ge 2 ] || usage
BASE=$1
shift
LCOVS=()
EXCLUDED=()
while [ $# -gt 0 ] && [ "$1" != "--" ]; do LCOVS+=("$1"); shift; done
[ $# -gt 0 ] && shift
EXCLUDED=("$@")
[ ${#LCOVS[@]} -gt 0 ] || usage

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "not in a git repository" >&2; exit 2; }
ROOT=$(realpath "$ROOT") || exit 2
git rev-parse --verify --quiet "$BASE^{commit}" >/dev/null || { echo "unknown base: $BASE" >&2; exit 2; }

TMP=$(mktemp -d) || exit 2
trap 'rm -rf "$TMP"' EXIT

# 1. Counts: "<report>\t<source path>\t<line>\t<count>" from every report.
: >"$TMP/sources"
: >"$TMP/da"
: >"$TMP/dirs"
i=0
for lcov in "${LCOVS[@]}"; do
  [ -f "$lcov" ] || { echo "report not found: $lcov" >&2; exit 2; }
  dir=$(cd "$(dirname "$lcov")" && pwd -P) || exit 2
  awk -v idx="$i" '/^SF:/ { print idx "\t" substr($0, 4) }' "$lcov" >>"$TMP/sources"
  awk -v idx="$i" -v OFS='\t' '
    /^SF:/ { sf = substr($0, 4) }
    /^DA:/ { split(substr($0, 4), a, ","); print idx, sf, a[1], a[2] }
  ' "$lcov" >>"$TMP/da"
  printf '%s\t%s\n' "$i" "$dir" >>"$TMP/dirs"
  i=$((i + 1))
done

# Each source path of each report, resolved to a repo path ("" when outside it).
: >"$TMP/map"
sort -u "$TMP/sources" | while IFS=$'\t' read -r idx sf; do
  dir=$(awk -F'\t' -v idx="$idx" '$1 == idx { print $2 }' "$TMP/dirs")
  real=""
  if [[ $sf == /* ]]; then
    real=$(realpath "$sf" 2>/dev/null)
  else
    for candidate in "$(dirname "$dir")/$sf" "$dir/$sf" "$ROOT/$sf"; do
      if [ -e "$candidate" ]; then real=$(realpath "$candidate" 2>/dev/null); break; fi
    done
  fi
  rel=""
  [[ -n $real && $real == "$ROOT"/* ]] && rel=${real#"$ROOT"/}
  printf '%s\t%s\t%s\n' "$idx" "$sf" "$rel" >>"$TMP/map"
done

# 2. Changed lines: "<repo path>\t<line>", added or modified files only.
git -c core.quotePath=false diff -U0 --no-color --no-ext-diff --no-renames --diff-filter=AM "$BASE" HEAD |
  awk -v OFS='\t' '
    /^\+\+\+ / { f = substr($0, 5); if (f == "/dev/null") f = ""; else sub(/^b\//, "", f); next }
    /^@@ / && f != "" {
      split($3, p, ","); start = substr(p[1], 2) + 0; n = (2 in p) ? p[2] + 0 : 1
      for (l = start; l < start + n; l++) print f, l
    }
  ' >"$TMP/changed"

printf '%s\n' "${EXCLUDED[@]+"${EXCLUDED[@]}"}" >"$TMP/excluded"

# 3. Join and report.
awk -F'\t' '
  FILENAME == ARGV[1] { if ($0 != "") excluded[$0] = 1; next }
  FILENAME == ARGV[2] { if ($3 != "") repo[$1 SUBSEP $2] = $3; next }
  FILENAME == ARGV[3] {
    f = repo[$1 SUBSEP $2]; if (f == "") next
    key = f SUBSEP $3
    if (!(key in count) || $4 + 0 > count[key]) count[key] = $4 + 0
    next
  }
  {
    f = $1; l = $2 + 0
    if (f in excluded) next
    if (!(f in order)) { order[f] = ++files; name[files] = f }
    lines[f, ++nlines[f]] = l
  }
  END {
    for (k = 1; k <= files; k++) {
      f = name[k]
      first = 0; last = 0
      for (j = 1; j <= nlines[f]; j++) {
        l = lines[f, j]
        if (!((f SUBSEP l) in count) || count[f, l] > 0) continue
        # A line some test runs between two uncovered lines splits the stretch.
        split_here = (first == 0)
        for (m = last + 1; !split_here && m < l; m++) if (((f SUBSEP m) in count) && count[f, m] > 0) split_here = 1
        if (split_here) { if (first) out(f, first, last); first = l }
        last = l
      }
      if (first) out(f, first, last)
    }
    exit printed ? 1 : 0
  }
  function out(f, a, b) { printed = 1; print (a == b) ? f ":" a : f ":" a "-" b }
' "$TMP/excluded" "$TMP/map" "$TMP/da" "$TMP/changed"
