#!/usr/bin/env bash
# PreToolUse hook on Edit and Write, for rstack's agents. A plugin agent can't carry
# its own hooks or permissionMode, so this hook, declared by the plugin, does both
# from the agent_type of the call:
# - rs-reviewer writes nothing. Every write is refused: git can't see what the
#   reviewer would write to the ignored .rstack/ files or outside the repo.
# - rs-tester and rs-dev edit the workspace without a prompt, as acceptEdits would:
#   inside the repo of the session, never under .git/. Elsewhere, the usual prompt.
# - rs-live writes only the proof of the live check, <repo>/.rstack/features/<slug>/live/,
#   without a prompt. Every other edit is refused: it changes no code, no spec.
# Any other agent, or the main session: no decision, the usual permissions apply.

source "$(dirname "$0")/_common.sh" 2>/dev/null || { echo "Blocked: _common.sh not found." >&2; exit 2; }

read_hook_input
AGENT=$(jq -r '.agent_type // empty' <<<"$HOOK_INPUT")
AGENT=${AGENT##*:} # rstack:rs-dev → rs-dev

case "$AGENT" in
  rs-reviewer)
    deny "the reviewer doesn't fix and writes nothing. Put the problem under \"Blocking\", with the check that would have caught it."
    ;;
  rs-tester | rs-dev)
    REAL=$(canonical_path "$HOOK_FILE") || exit 0
    ROOT=$(git -C "${HOOK_CWD:-$PWD}" rev-parse --show-toplevel 2>/dev/null) || exit 0
    ROOT=$(realpath "$ROOT") || exit 0
    case "$REAL" in
      "$ROOT"/.git/* | "$ROOT"/.git) exit 0 ;;
      "$ROOT"/*) echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"rstack: the tester and the dev edit the workspace"}}' ;;
    esac
    exit 0
    ;;
  rs-live)
    REAL=$(canonical_path "$HOOK_FILE") || deny "the live check agent writes only .rstack/features/<slug>/live/."
    ROOT=$(git -C "${HOOK_CWD:-$PWD}" rev-parse --show-toplevel 2>/dev/null) \
      || deny "the live check agent writes only .rstack/features/<slug>/live/."
    ROOT=$(realpath "$ROOT") || exit 0
    REST=${REAL#"$ROOT"/.rstack/features/}
    if [ "$REST" != "$REAL" ] && [[ $REST =~ ^[^/]+/live/.+$ ]]; then
      echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"rstack: the live check agent writes its proof"}}'
      exit 0
    fi
    deny "the live check agent writes only .rstack/features/<slug>/live/ (the screenshots, report.md), never code or the spec."
    ;;
esac
exit 0
