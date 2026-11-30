#!/usr/bin/env bash
# Usage: criteria-map.sh <spec> [<test file>...]
#
# Checks that every ID of a spec names at least one of its tests: the acceptance
# criteria (`- [ ] AC1 — …` under "## Acceptance criteria") and the behaviours of
# the test strategy (`- B1 → …` under "### Test strategy"). The tester writes the
# IDs a test observes in its name, so an ID found in no test file is a criterion
# or a behaviour no test observes.
#
# Prints each missing ID with its line of the spec. Exit 0: every ID is in a test
# file (or the spec has none). Exit 1: IDs are missing. Exit 2: bad usage.
# It finds a missing test, never a weak one: the reviewer reads the assertions.

set -u

[ $# -ge 1 ] || { echo "usage: criteria-map.sh <spec> [<test file>...]" >&2; exit 2; }
SPEC=$1
shift
[ -f "$SPEC" ] || { echo "spec not found: $SPEC" >&2; exit 2; }
for f in "$@"; do
  [ -f "$f" ] || { echo "test file not found: $f" >&2; exit 2; }
done

# "<ID><TAB><line>" for each criterion and each behaviour of the spec.
ids=$(awk '
  /^## /  { section = $0 }
  /^### / { sub3 = $0 }
  /^## Acceptance criteria/ { sub3 = "" }
  section ~ /^## Acceptance criteria/ && match($0, /^- \[[ xX]\] AC[0-9]+/) {
    id = substr($0, RSTART + 6, RLENGTH - 6); print id "\t" $0; next
  }
  section ~ /^## Technical plan/ && sub3 ~ /^### Test strategy/ && match($0, /^- B[0-9]+ /) {
    id = substr($0, 3, RLENGTH - 3); print id "\t" $0
  }
' "$SPEC")

missing=0
while IFS=$'\t' read -r id line; do
  [ -n "$id" ] || continue
  if [ $# -eq 0 ] || ! grep -qw -- "$id" "$@"; then
    echo "$id — no test names it: $line"
    missing=1
  fi
done <<<"$ids"

exit $missing
