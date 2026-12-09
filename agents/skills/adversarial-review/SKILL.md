---
name: adversarial-review
description: Orchestrate an adversarial PR review in T3 Code — Codex and Claude review the same PR blind and in parallel, cross-examine each other's findings, converge on a must-fix list, then the orchestrator implements the agreed fixes and has the opposing model verify them. Use only when the user asks for an adversarial, dual-model, or Codex-vs-Claude review.
argument-hint: '[PR number, URL, or branch] [--report-only] [--rounds N]'
disable-model-invocation: true
metadata:
  opencode/slash: 'true'
---

# Adversarial Review (Codex vs Claude, orchestrated in T3)

You are the **orchestrator and judge**. Two reviewers from different model
families find bugs on their own; you keep the ledger, settle disputes, and
implement only what survives. Different model families have different blind
spots, so you get the most from them by keeping the first pass
**independent**. Debate comes after.

Arguments: `$ARGUMENTS`. Target = PR number/URL/branch, else the current
branch's PR, else the current branch vs its base. `--report-only` stops after
the verdict (step 5). `--rounds N` caps cross-examination rounds (default 1,
max 2).

This skill needs T3's `delegate_task`. If it is missing, say so and stop. Do
not fall back to the Agent tool, shell CLIs, or Workflow.

## 0. Setup

1. Call `orchestrator_capabilities` once (`search: "codex"` too). Choose:
   - **Codex reviewer**: the strongest available `codex` model,
     `reasoningEffort: "high"`.
   - **Claude reviewer**: `claudeAgent` / `claude-opus-5-5` (or the newest
     Opus listed), `effort: "high"`.

   If either provider is unavailable, tell the user and stop. Do not swap in
   a different provider.
2. Resolve the target: `gh pr view <target> --json number,url,title,body,baseRefName,headRefName,headRefOid`.
   Make sure the working tree is on the PR head (`git rev-parse HEAD`). If it
   is not and the tree is dirty, ask the user before switching. Record the
   head SHA and `git status --porcelain` as the baseline.
3. Collect context for the brief: PR title and body, linked ticket text if
   any, the base branch, `git diff --stat <base>...HEAD`, and the repo's
   agent-guidance files (`AGENTS.md`, `CLAUDE.md`, `CODING_STANDARDS.md`, and
   any task guides they point to for the touched areas).

## 1. Blind parallel review

Start **both** reviewers in the same turn with `delegate_task`
(`role: "review"`, `mode: "async"`, `isolation: "shared"`). Give both the
**identical brief** below. Neither sees the other's output. Then follow each
delegate's `next` until both finish. Do not poll.

Reviewer brief (fill in the `<…>` parts):

```
You are reviewing PR <url> ("<title>"), head <sha>, base <base>.
Intent: <PR body / ticket summary>.
Repo guidance to apply: <file list>.

READ-ONLY. Do not edit, stage, commit, push, or comment on GitHub. Running
tests and read-only commands is fine.

Review `git diff <base>...HEAD`, reading as much surrounding code as you need.
Hunt for defects that would bite in production or in a future change:
correctness, data integrity, security/authz (multi-tenant leaks), concurrency
and transactions, migrations and deploy safety, error handling, and missing or
wrong tests for changed behavior. Report style nits only if they break a
documented repo rule.

Report each finding as one entry:
- id: R<n>
- severity: blocker | major | minor
- file:line
- claim: one sentence stating the defect
- failure_scenario: concrete inputs/state → wrong outcome
- evidence: code you read, a command you ran, or a test you wrote (paste output)
- confidence: high | medium | low
- suggested_fix: one or two sentences

Rank findings by severity, then confidence. Report nothing you could not
ground in the code. "None found" is a valid answer. Finish with one line
listing what you checked and found clean.
```

## 2. Build the ledger

Merge the two reports into one ledger, deduped by root cause (not by line).
Tag each item:

- **AGREED**: both reviewers found it on their own. This is a strong signal,
  but still confirm it against the code yourself.
- **CODEX-ONLY** / **CLAUDE-ONLY**: found by one side only. These go to
  cross-examination.

Give each item a stable id (`F1`, `F2`, …) and keep a short one-line summary
of each source finding.

## 3. Cross-examination (adversarial round)

For each reviewer, start a **new** `delegate_task` (never `t3_thread_send`)
with the same model and options. Include the original brief context and the
**other** side's single-source findings. Also include any AGREED items whose
severity or fix the reviewers disagree on. Ask for a verdict on each:

```
Another reviewer reported the findings below on the same PR. For each, try
to refute it: read the code, and run or write a test if that settles it.
Verdict per id:
- CONFIRM — real defect (add evidence or a sharper failure scenario)
- REFUTE — not a defect (cite the code or test output that proves it)
- DOWNGRADE — real but lower severity, or a nit (say why)
- UNSURE — cannot settle without information you lack (say what)
Do not defer to the other reviewer. Agree only when the evidence holds.
READ-ONLY, same rules as before.
```

Run both cross-examinations in parallel. If `--rounds 2`, one more round may
go only to items still contested, with each side's rebuttal attached. Never
run more than two rounds. Debates that go longer drift into agreeing for the
sake of it, not into finding the truth.

## 4. Adjudicate

You are the judge, not a vote counter. For every ledger item, read the cited
code yourself. Then classify it:

- **MUST-FIX**: AGREED and confirmed by you, or single-source that the other
  side CONFIRMED (or failed to REFUTE with evidence) and you confirmed.
  Severity is blocker or major, or minor with a trivial, safe fix.
- **DISPUTED**: there is credible evidence on both sides that you cannot
  settle with a quick test. Do not fix it. Put it to the user.
- **REJECTED**: refuted with evidence, or it does not hold up when you read
  the code.
- **DEFERRED**: real, but out of scope for this PR or large enough to need
  its own design. Recommend a follow-up.

Evidence beats argument. When a failing test would settle an item, write it
(see step 6). A reproduction outranks both reviewers.

## 5. Verdict report

Show the user a compact table: id, severity, file:line, one-line claim,
source (`agreed` / `codex` / `claude`), cross-exam result, and your ruling.
Below it, list the DISPUTED items with each side's strongest argument. Add
one line of stats: findings per reviewer, overlap, confirmed or refuted
counts.

If `--report-only`, stop here and ask which items to fix.

If any MUST-FIX item calls for an architectural change or edits across many
files, stop and ask before implementing.

## 6. Implement agreed fixes

You implement them yourself, in this checkout. Do not delegate the fixes.

1. Follow the repo's coding and testing conventions (load any skills its
   guidance names for the touched areas).
2. Where practical, write a regression test first and watch it fail, then
   fix and watch it pass.
3. Make the smallest correct change per item. Do not refactor nearby code.
4. Run the focused tests for each touched area, then the repo's lint,
   typecheck, and format commands for the touched languages.
5. Do **not** commit, push, or post PR comments unless the user asked. If
   they asked you to commit, use one commit per logical fix and follow the
   repo's commit guide.

## 7. Verification pass

Start one new `delegate_task` with the **Codex** reviewer (it is the opposite
family from you, the implementer). Give it the MUST-FIX list and
`git diff <head-sha>` of your fixes. Ask, per item: is it fixed, did the fix
introduce a regression, is the test meaningful. Read-only. Fix anything valid
it finds; if a second pass is still needed, report to the user instead of
looping.

## 8. Final report

- What was fixed (id → file:line, test added), with verification-pass status.
- DISPUTED and DEFERRED items that need the user's decision.
- Tests and checks that were run, with pass/fail. Say so plainly if any
  failed.
- Links to the reviewer child threads.

Before handing back, `task_cancel` any delegate still running, and confirm
the reviewers made no edits: `git status --porcelain` must match the
baseline, apart from your own fixes.
