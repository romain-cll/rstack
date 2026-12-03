#!/usr/bin/env bash
# Tests of plugin/scripts/criteria-map.sh, diff-coverage.sh, live-proof.sh and of the
# rs-live case of agent-edits.sh.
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
mkdir -p "$REPO/app/src" "$REPO/app/coverage"
cd "$REPO" || exit 1
git init -q
git config user.name test
git config user.email test@example.com
printf 'a\nb\nc\nd\ne\nf\ng\nh\n' >app/src/old.ts
git add -A
git commit -qm base
BASE=$(git rev-parse HEAD)

# old.ts: lines 2-7 changed; new.ts added; a component, a migration and a doc
# added, which the report's config leaves out.
printf 'a\nB\nC\nD\nE\nF\nG\nh\n' >app/src/old.ts
printf 'one\ntwo\nthree\n' >app/src/new.ts
printf 'x\n' >app/src/migration.ts
printf 'export const Card = () => null\n' >app/src/Card.tsx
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

check "diff-coverage: changed lines no test runs; files the report leaves out ignored" 1 \
"app/src/new.ts:2
app/src/old.ts:4-6" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" app/coverage/lcov.info -- app/src/old.test.ts

# A second report, absolute paths, runs old.ts 4 and 6: a line is covered when
# any report runs it.
cat >"$TMP/other.info" <<EOF
SF:$REPO/app/src/old.ts
DA:4,3
DA:6,1
end_of_record
EOF
check "diff-coverage: counts merged across reports" 1 \
"app/src/new.ts:2" \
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
"app/src/old.ts:2-3
app/src/old.ts:6" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" "$TMP/split.info"

cat >"$TMP/all.info" <<'EOF'
SF:app/src/old.ts
DA:2,1
end_of_record
EOF
check "diff-coverage: nothing to report" 0 "" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" "$TMP/all.info" -- app/src/new.ts

check "diff-coverage: unknown base" 2 "unknown base: nope" \
  bash "$SCRIPTS/diff-coverage.sh" nope app/coverage/lcov.info
check "diff-coverage: missing report" 2 "report not found: none.info" \
  bash "$SCRIPTS/diff-coverage.sh" "$BASE" none.info

# --- live-proof.sh -----------------------------------------------------------

# check_match <name> <expected exit> <regex the output must match> <command...>
check_match() {
  local name=$1 code=$2 regex=$3 output actual
  shift 3
  output=$("$@" 2>&1)
  actual=$?
  if [ "$actual" != "$code" ] || ! grep -Eq -- "$regex" <<<"$output"; then
    FAILED=1
    printf 'FAIL %s\n  exit: %s (expected %s)\n  output:\n%s\n  expected to match: %s\n' "$name" "$actual" "$code" "$output" "$regex"
  else
    printf 'ok   %s\n' "$name"
  fi
}

LREPO=$TMP/live-repo
mkdir -p "$LREPO"
git -C "$LREPO" init -q
git -C "$LREPO" config user.name test
git -C "$LREPO" config user.email test@example.com
printf 'x\n' >"$LREPO/code.ts"
git -C "$LREPO" add -A
GIT_AUTHOR_DATE=2026-01-01T12:00:00Z GIT_COMMITTER_DATE=2026-01-01T12:00:00Z git -C "$LREPO" commit -qm feature

LSPEC=$TMP/live-spec.md
cat >"$LSPEC" <<'EOF'
# Feature

## Technical plan

### Live check
- L1 — Home → click Save → the list shows the item
- L2 — Settings → toggle dark mode → the page turns dark

### Risks
- None
EOF
LDIR=$TMP/live
FRESH=202606010000
STALE=202512010000

# live_setup <report lines...>: a fresh live folder with the report and both screenshots.
live_setup() {
  rm -rf "$LDIR"
  mkdir -p "$LDIR"
  printf '%s\n' "$@" >"$LDIR/report.md"
  : >"$LDIR/L1.png"
  : >"$LDIR/L2.png"
  touch -t $FRESH "$LDIR/L1.png" "$LDIR/L2.png"
}
# live_proof <spec>: live-proof.sh run from inside the repo.
live_proof() { (cd "$LREPO" && bash "$SCRIPTS/live-proof.sh" "$1" "$LDIR"); }

R1='- L1 ✓ Home → click Save — L1.png'
R2='- L2 ✓ Settings → toggle dark mode — L2.png'

live_setup "$R1" "$R2"
check "AC1 — live-proof: every path ✓ with a fresh screenshot" 0 "" \
  live_proof "$LSPEC"

live_setup "$R1" "$R2"
rm "$LDIR/L2.png"
check_match "AC2 — live-proof: a missing screenshot is named" 1 'L2.*no screenshot' \
  live_proof "$LSPEC"

live_setup "$R1" "$R2"
touch -t $STALE "$LDIR/L1.png"
check_match "AC3 — live-proof: a screenshot older than HEAD is stale" 1 'L1.*stale' \
  live_proof "$LSPEC"

# The author date, not the committer date, dates HEAD: a rebase keeps the first, moves the second.
# live_proof_at <author date> <committer date>: a fresh repo whose HEAD carries both dates.
live_proof_at() {
  local repo=$TMP/live-repo-dates
  rm -rf "$repo"
  mkdir -p "$repo"
  git -C "$repo" init -q
  git -C "$repo" config user.name test
  git -C "$repo" config user.email test@example.com
  printf 'x\n' >"$repo/code.ts"
  git -C "$repo" add -A
  GIT_AUTHOR_DATE=$1 GIT_COMMITTER_DATE=$2 git -C "$repo" commit -qm feature
  (cd "$repo" && bash "$SCRIPTS/live-proof.sh" "$LSPEC" "$LDIR")
}

live_setup "$R1" "$R2"
check "AC1 — live-proof: a rebased HEAD (old author date, new committer date) keeps the proof" 0 "" \
  live_proof_at 2026-01-01T12:00:00Z 2026-12-01T12:00:00Z

live_setup "$R1" "$R2"
check_match "AC3 — live-proof: stale by the author date, even when the committer date is older" 1 'L1.*stale' \
  live_proof_at 2026-09-01T12:00:00Z 2026-01-01T12:00:00Z

R2X='- L2 ✗ Settings → toggle dark mode — the page stayed light'
live_setup "$R1" "$R2X"
check_match "AC4 — live-proof: a ✗ prints its report line verbatim" 1 "^- L2 ✗ Settings → toggle dark mode — the page stayed light$" \
  live_proof "$LSPEC"

live_setup "$R2"
check_match "AC5 — live-proof: a path with no report line is not walked" 1 'L1.*not walked' \
  live_proof "$LSPEC"

printf '# Feature\n\n## Technical plan\n\n### Live check\n- none — no app: scripts and markdown\n\n### Risks\n- None\n' >"$TMP/live-none.md"
rm -rf "$LDIR"
check "AC6 — live-proof: a live check of none needs no proof" 0 "" \
  live_proof "$TMP/live-none.md"

check_match "B1 — live-proof: no argument is a usage error" 2 'usage' \
  bash "$SCRIPTS/live-proof.sh"
check_match "B1 — live-proof: a missing spec is a usage error" 2 'not found' \
  bash "$SCRIPTS/live-proof.sh" "$TMP/none.md" "$LDIR"

# --- agent-edits.sh, rs-live -------------------------------------------------

# hook <agent> <tool> <file>: the hook fed a PreToolUse payload from inside the repo.
hook() {
  jq -nc --arg a "$1" --arg t "$2" --arg f "$3" --arg c "$LREPO" \
    '{agent_type: $a, tool_name: $t, tool_input: {file_path: $f}, cwd: $c}' |
    bash "$SCRIPTS/agent-edits.sh"
}

check_match "AC7 — agent-edits: rs-live writes its report without a prompt" 0 '"permissionDecision":"allow"' \
  hook rs-live Write "$LREPO/.rstack/features/my-feature/live/report.md"
check_match "AC7 — agent-edits: the plugin-prefixed rs-live too" 0 '"permissionDecision":"allow"' \
  hook rstack:rs-live Write "$LREPO/.rstack/features/my-feature/live/report.md"
check_match "AC8 — agent-edits: rs-live can't write code" 2 'Blocked' \
  hook rs-live Write "$LREPO/code.ts"
check_match "AC8 — agent-edits: rs-live can't edit code" 2 'Blocked' \
  hook rs-live Edit "$LREPO/code.ts"
check_match "AC8 — agent-edits: rs-live can't touch the spec" 2 'Blocked' \
  hook rs-live Edit "$LREPO/.rstack/features/my-feature.md"
check_match "AC8 — agent-edits: rs-live can't write outside the repo" 2 'Blocked' \
  hook rs-live Write "$TMP/outside.md"

exit $FAILED
