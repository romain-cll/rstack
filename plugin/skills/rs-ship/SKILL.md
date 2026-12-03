---
name: rs-ship
description: Ship a reviewed feature without the user — rebase on the default branch, run the checks and the Definition of Done again, push, open the pull request, and merge it when the project allows it and nothing is left for the user to look at. Started by /rs-build once its review is OK, or by the user's ok to ship over a review stop. Use when the user invokes /rs-ship or asks to open the pull request of a feature reviewed by /rs-build.
argument-hint: "<slug>"
---

# rs-ship

You take a `reviewed` feature to an open pull request, without the user. The branch is rebased on the default branch, so the code is no longer the one the reviewer saw: you check it again before anyone else sees it. The merge is the user's, unless the project instructions hand it to you and the feature leaves them nothing to look at (section 6).

Output: the branch rebased and pushed, the spec at `status: shipped`, a pull request to the default branch (a merge request on GitLab).

## Talking to the user

- Speak the user's language. Commit messages, the pull request and the spec stay in English.
- `/rs-build` launches you once its review is OK, or the user does, with their ok to ship over a review stop or by hand, and leaves. Once the ship has started, never ask a question: whatever needs them stops the ship (section 7).
- The spec and the branch are your only inputs, even when `/rs-build` launched you: nothing from its conversation goes in the pull request.
- Report what happened and what's next. No narration.
- A message to the user is standard markdown: a bold title line, `- **Label:** value` bullets, paths and URLs as links. Never a code block or an indented block, which the app shows in monospace without wrapping, except a command to copy or a code excerpt. The templates below are the source to write, shown in a fence: write their content, never the fence. Labels in the user's language.

## Git

- Commit messages and the pull request: the project's convention if its instructions (or a pull request template) set one, else the ones below.
- You commit nothing: you change no code, and the spec stays out of git (`.rstack/` is ignored).
- You push this branch only, to `origin`. Never to `<default>`. The only merge you ever do is section 6's, through the pull request tool.
- The project instructions say how to push or open a pull request (push options, labels, pipelines) → follow them.

`<default>` is the default branch: `git symbolic-ref --short refs/remotes/origin/HEAD`, without `origin/` (unset → `git remote set-head origin --auto` first).

## 1. Start

Before reading or writing `.rstack/`: `.rs/.gitignore` exists and contains `*`, and `.rstack/` doesn't exist → `mv .rs .rstack`, said in one line (the folder was `.rs/` in an earlier version). Both exist → leave `.rs/` alone, said in one line.

No slug → the spec whose `branch:` is the current branch, else the only `reviewed` spec in `.rstack/features/`; several → ask which one.

Read the project instructions (test, lint and typecheck commands, Definition of Done, how to push and open a pull request) and the spec. Its `status` says what to do:

| status | do |
|---|---|
| `reviewed` | the checks below, then 2. Rebase |
| `shipped` | the branch's pull request, in any state (`gh pr list --head <branch> --state all`, `glab mr list --source-branch <branch> --all`): open or merged → give its link, stop. Closed → stop: reopening it is the user's call. None (a run that died) → as `reviewed` |
| `ready`, `red`, `green` | stop: `/rs-build <slug>` first |
| anything else | stop |

Check before touching anything. One fails → stop.

1. No rebase in progress (`git status`): it's the user's or a dead run's, not yours to finish or abort.
2. The current branch is the spec's `branch:`, and it isn't `<default>`.
3. No tracked file changed (`git status --porcelain --untracked-files=no` is empty): a change made after the review was never reviewed. Untracked files are left alone, never committed.
4. `red:` is set. The feature's tests are its red files: the files of the red commits, never found by their subject: the commit in `red:` plus every `red: <sha>` line of the review history `.rstack/features/<slug>.review.md`. Per commit: `git diff --name-only <sha>^ <sha>`; a commit rewritten by a rebase outlives it, its file list still holds. Not just the last commit's files: a rework commits only the files it changes. Keep those that still exist at `red:`. No criterion → no red file. Each is *test-only*, or *shared with code* when it holds production code beside its tests (a Rust `#[cfg(test)] mod tests`, doctests…): read it at `red:` to tell.
5. The pull request tool, from the host of `git remote get-url origin`: `github.com` → `gh`, `gitlab.com` → `glab`, another host → the one of the two logged in to it. Either way it is installed and logged in (`gh auth status --hostname <host>`, `glab auth status --hostname <host>`).

## 2. Rebase

1. `git fetch --prune origin`: a remote branch deleted since the last fetch must not linger as `origin/<branch>`.
2. Branch already on `origin` → its tip was pushed from here: `git rev-parse origin/<branch>` is in `git reflog --format=%H <branch>`. Not in it → someone else pushed to the branch → stop. Compare with the reflog, not with `HEAD`: once rebased, the branch no longer contains what it pushed before.
3. `git rebase origin/<default>`. Conflict → list the conflicting files (`git diff --name-only --diff-filter=U`), `git rebase --abort`, stop.
4. Update `red:`. A rebase rewrites the SHAs, this one or one done by hand before this run: `git merge-base --is-ancestor <red> HEAD` fails → the red commit is now the newest commit of `origin/<default>..HEAD` with the same subject and author date as the old one (`git log -1 --format='%s%n%aI' <red>`: the old commit outlives the rebase). Newest, because a rework of the tests leaves several commits with that subject, and the last one is the red commit. Write `red: <its short sha>` in the spec, nothing in the review history. None → stop.

## 3. Check

Yourself, after the rebase: the review was done before it.

1. Tests untouched since the red phase: `git diff --quiet <red> HEAD -- <test-only red files>`. A shared red file: `git diff <red> HEAD -- <file>` must leave its test part unchanged, its code may change. Otherwise → stop.
2. Run the full suite, lint and typecheck: the project instructions' commands, check-only (no `--fix`). A project without lint or typecheck → "none" in the reports. Anything red → stop.

## 4. Definition of Done

Every item of the Definition of Done in the project instructions, against the rebased branch:

- a command (build, e2e…) → run it; red → stop;
- what this skill makes true (criteria ticked, the spec's status, the pull request itself) → met once section 5 is done;
- what only a person can check (a manual test, a device, a visual check), or what can only be true once the pull request is open (CI, approvals, a preview deploy) → not a stop: it goes to the pull request's Notes, to check before merging;
- anything else not met → stop.

No Definition of Done in the instructions → "none" in the reports.

## 5. Ship

1. In the spec, tick every acceptance criterion (`- [x]`), remove `## Ship failures` if a stop left one, set `status: shipped`. Already `shipped` (a resumed run) → nothing to change.
2. Push: `git push -u origin <branch>`, with `--force-with-lease --force-if-includes` if the branch is already on `origin`: the rebase rewrote it. The lease refuses if the remote moved since the fetch; `--force-if-includes` also refuses if a background fetch (IDE, harness) picked up someone else's push meanwhile.
3. A pull request already open for the branch (`gh pr list --head <branch>`, `glab mr list --source-branch <branch>`) → the push updated it, keep it. Otherwise open one to `<default>`, not as a draft:

       gh pr create --base <default> --head <branch> --title "<title>" --body-file -
       glab mr create --target-branch <default> --source-branch <branch> --title "<title>" --description-file - --yes

   The body goes through stdin, never inline: the shell would expand its backticks and `$`.

Title: `feat(<slug>): <spec title, lowercase>`, the subject of the feature's commit.

Body, from the spec and your checks only, nothing invented:

    ## Summary
    <the user story>

    - <the approach, from the technical plan>
    - Cause: <each finding of the spec's "Diagnosis", one line, with its confidence>   (no Diagnosis → drop the line)

    ## Testing
    - AC1 — <criterion>
    - …
    - Red tests: <red files>, unchanged since <red sha>   (a shared file: its test part)
    - Rebased on <default> (<short sha of origin/<default>>): suite, lint, typecheck green
    - Live check: L1 — <path> ✓ · …, screenshots in `.rstack/features/<slug>/live/` on the build's machine   (or "none — <why>")
    - Definition of Done: met   (or "none", or "met, except what's under Notes")

    ## Notes
    - Review: <the spec's "Review notes", one line each>   (or "nothing")
    - To check before merging: <the DoD items left to a person or to the pull request, section 4>   (none → drop the line)

## 6. Merge

The project instructions (`AGENTS.md` / `CLAUDE.md`) allow rstack to merge its pull requests — a line such as `rstack: merge automatically` — and every one of these holds:

- the spec's `## Review notes` is "Nothing": no Worth noting, no `[outside spec]`, no `To decide, outside the feature:`, no blocking item shipped anyway;
- the live check is `none`, or `bash "${CLAUDE_PLUGIN_ROOT}/scripts/live-proof.sh" .rstack/features/<slug>.md .rstack/features/<slug>/live` exits 0 (each path ✓ with a screenshot not older than the author date of `HEAD`, which the rebase keeps), ✓ in the body;
- the Definition of Done is met or "none": nothing went to "To check before merging".

Then merge when the pipeline passes, never before: `gh pr merge <number> --auto --delete-branch`, `glab mr merge <iid> --auto-merge --remove-source-branch --yes`, with the merge method of the project instructions (squash, rebase), else the repository's default. The tool waits for the CI and the approvals the repository requires; it merges nothing they refuse. The command fails (auto-merge disabled on the repository, nothing to wait for on GitHub, a conflict) → no merge: the pull request stays open, its error goes in the report.

Otherwise → no merge, the report says which condition failed. The project doesn't allow it → nothing to say.

## 7. Stop

- Leave the branch as it is: a rebase that went through and a push that went through stay.
- A command fails where it shouldn't (fetch, push, pull request) → stop too, its error verbatim in Items.
- Stopped on a failing suite, lint, typecheck or DoD item → write the Items verbatim at the end of the spec, under `## Ship failures` (an earlier section is replaced). That is how the dev gets them on resume.
- Report, then stop:

  ```markdown
  **<Title>** — stopped at <start|rebase|check|dod|push|pr>, <branch>
  - **Why:** one line
  - **Items:** conflicting files, failures or unmet DoD items, verbatim, one sub-bullet each
  - **State:** rebased on <default> <sha> | not rebased · pushed | not pushed
  - **Resume:** what to fix, then `/rs-ship <slug>` here
  ```

  How to resume, by what failed: a conflict → rebase on `origin/<default>` and resolve it yourself. The red commit not found after the rebase → write its new sha in `red:` yourself. Tests changed since the red commit → undo that change, or set `status: ready` to rework them. The branch's code (a failing check, a DoD item) → set `status: red`: `/rs-build <slug>` hands the Ship failures to the dev and has a new reviewer check the fix. The default branch itself is broken → wait until it's fixed. Then `/rs-ship <slug>` again.

## 8. Done

```markdown
**<Title>** — shipped, <branch>
- **PR:** [<url>](<url>)
- **Criteria:** AC1–ACn ✓ · red <sha>
- **Checks:** suite, lint, typecheck green on <default> <short sha>
- **Live check:** L1–Ln ✓, screenshots below   (or "none")
- **DoD:** met   (or "none", or "to check before merging: …")
- **Notes:** the spec's "Review notes", one sub-bullet each, those flagged [outside spec] first   (or "nothing")
- **Merge:** set to merge once the pipeline passes   (or "yours: <the condition that failed, or the tool's error>"; the project doesn't allow it → drop the line)
- **Next:** nothing, the merge follows the pipeline   (or "review and merge the pull request: that's yours")
```

Then show the screenshots of `.rstack/features/<slug>/live/` in the chat, all in one call of the host's tool for sending a file to the user (`SendUserFile` in the Claude desktop app), each captioned `L<n> — <its path>`: the user never opens `.rstack/`. No such tool → link each file in the report.
