#!/usr/bin/env bash
# Tests of plugin/scripts/criteria-map.sh and plugin/scripts/diff-coverage.sh.
# Run from anywhere: bash plugin/tests/scripts.test.sh. Exit 1 on any failure.

set -u

SCRIPTS=$(cd "$(dirname "$0")/../scripts" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
FAILED=0

# check <name> <expected exit> <expected output> <command...>
check() {
  local name=$1 code=$2 expected=$3 output actual
  shift 3
  output=$("$@" 2>&1)
  actual=$?
  if [ "$actual" != "$code" ] || [ "$output" != "$expected" ]; then
    FAILED=1
    printf 'FAIL %s\n  exit: %s (expected %s)\n  output:\n%s\n  expected:\n%s\n' "$name" "$actual" "$code" "$output" "$expected"
  else
    printf 'ok   %s\n' "$name"
  fi
}

# --- criteria-map.sh ---------------------------------------------------------

SPEC=$TMP/spec.md
cat >"$SPEC" <<'EOF'
# Feature

## Acceptance criteria
- [ ] AC1 — Given a, when b, then c
- [x] AC2 — Given d, when e, then f

## Out of scope
- [ ] AC9 — not a criterion, only a line in another section

## Technical plan

### Tasks (ordered)
- B7 not a behaviour, a task line

### Test strategy
- AC1 → unit — c
- B1 → unit — a manager of another establishment is refused
- Coverage: `jest --coverage` → coverage/lcov.info
EOF

cat >"$TMP/full.test.ts" <<'EOF'
test('AC1 — c', () => {})
test('AC2 B1 — f, and the refusal', () => {})
EOF
cat >"$TMP/partial.test.ts" <<'EOF'
test('AC10 — ten', () => {})
test('AC2 — f', () => {})
EOF

check "criteria-map: every ID named" 0 "" \
  bash "$SCRIPTS/criteria-map.sh" "$SPEC" "$TMP/full.test.ts"
check "criteria-map: missing IDs, AC10 is not AC1, other sections ignored" 1 \
"AC1 — no test names it: - [ ] AC1 — Given a, when b, then c
B1 — no test names it: - B1 → unit — a manager of another establishment is refused" \
  bash "$SCRIPTS/criteria-map.sh" "$SPEC" "$TMP/partial.test.ts"
check "criteria-map: IDs spread over several files" 0 "" \
  bash "$SCRIPTS/criteria-map.sh" "$SPEC" "$TMP/partial.test.ts" "$TMP/full.test.ts"
check "criteria-map: no test file, every ID missing" 1 \
"AC1 — no test names it: - [ ] AC1 — Given a, when b, then c
AC2 — no test names it: - [x] AC2 — Given d, when e, then f
B1 — no test names it: - B1 → unit — a manager of another establishment is refused" \
  bash "$SCRIPTS/criteria-map.sh" "$SPEC"
printf '# UI only\n\n## Acceptance criteria\n\n## Technical plan\n' >"$TMP/ui.md"
check "criteria-map: a spec with no criterion" 0 "" \
  bash "$SCRIPTS/criteria-map.sh" "$TMP/ui.md"
check "criteria-map: missing spec" 2 "spec not found: $TMP/none.md" \
  bash "$SCRIPTS/criteria-map.sh" "$TMP/none.md"

# --- diff-coverage.sh --------------------------------------------------------

REPO=$TMP/repo
mkdir -p "$REPO/app/src" "$REPO/app/coverage" "$REPO/lib"
cd "$REPO" || exit 1
git init -q
git config user.name test
git config user.email test@example.com
printf 'a\nb\nc\nd\ne\nf\ng\nh\n' >app/src/old.ts
git add -A
git commit -qm base
BASE=$(git rev-parse HEAD)

# old.ts: lines 2-7 changed; new.ts and a never loaded file added; a doc added.
printf 'a\nB\nC\nD\nE\nF\nG\nh\n' >app/src/old.ts
printf 'one\ntwo\nthree\n' >app/src/new.ts
printf 'x\n' >app/src/migration.ts
printf 'x\n' >lib/helper.ts
printf 'type T = 1\n' >app/src/types.d.ts
printf '# doc\n' >app/README.md
printf 'test\n' >app/src/old.test.ts
git add -A
git commit -qm feature

# Report of the app, relative paths: old.ts 2-3 run, 4 not, 5 no count (a
# comment), 6 not, 7 run; line 1 not run but unchanged; new.ts 2 not run.
cat >app/coverage/lcov.info <<'EOF'
TN:
SF:src/old.ts
DA:1,0
DA:2,1
DA:3,4
DA:4,0
DA:6,0
DA:7,2
DA:8,0
end_of_record
SF:src/new.ts
DA:1,1
DA:2,0
DA:3,1
end_of_record
SF:src/old.test.ts
DA:1,0
end_of_record
EOF

# lib/helper.ts is outside app/, the report's project: another app, not measured.
check "diff-coverage: changed lines no test runs, loaded by no test in the report's project" 1 \
"app/src/migration.ts — loaded by no test
app/src/new.ts:2
app/src/old.ts:4-6" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" app/coverage/lcov.info -- app/src/old.test.ts

cat >"$TMP/only-new.info" <<'EOF'
SF:app/src/new.ts
DA:1,1
end_of_record
EOF
check "diff-coverage: a file loaded by no test is enough to fail, never a .d.ts" 1 \
"app/src/migration.ts — loaded by no test" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" "$TMP/only-new.info" -- app/src/old.ts app/src/old.test.ts lib/helper.ts

# A second report, absolute paths, runs old.ts 4 and 6 and loads lib/helper.ts:
# a line is covered when any report runs it.
cat >"$TMP/other.info" <<EOF
SF:$REPO/app/src/old.ts
DA:4,3
DA:6,1
end_of_record
SF:$REPO/lib/helper.ts
DA:1,1
end_of_record
EOF
check "diff-coverage: counts merged across reports" 1 \
"app/src/migration.ts — loaded by no test
app/src/new.ts:2" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" app/coverage/lcov.info "$TMP/other.info" -- app/src/old.test.ts

# A covered line between two uncovered ones splits the stretch.
cat >"$TMP/split.info" <<'EOF'
SF:app/src/old.ts
DA:2,0
DA:3,0
DA:4,1
DA:6,0
end_of_record
EOF
check "diff-coverage: a run line splits the stretch, repo-relative path" 1 \
"app/src/migration.ts — loaded by no test
app/src/new.ts — loaded by no test
app/src/old.ts:2-3
app/src/old.ts:6
lib/helper.ts — loaded by no test" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" "$TMP/split.info" -- app/src/old.test.ts

cat >"$TMP/all.info" <<'EOF'
SF:app/src/old.ts
DA:2,1
end_of_record
EOF
check "diff-coverage: nothing to report" 0 "" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" "$TMP/all.info" -- app/src/new.ts app/src/migration.ts lib/helper.ts app/src/old.test.ts

check "diff-coverage: unknown base" 2 "unknown base: nope" \
  bash "$SCRIPTS/diff-coverage.sh" nope app/coverage/lcov.info
check "diff-coverage: missing report" 2 "report not found: none.info" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" none.info

exit $FAILED
