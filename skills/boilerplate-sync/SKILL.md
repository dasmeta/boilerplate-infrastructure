---
name: boilerplate-sync
description: Use when the user asks to sync, update, or upgrade this customer infrastructure repository with the DasMeta boilerplate (for example "sync with boilerplate"). Brings boilerplate-owned files to a tagged release as one reviewed PR, merges local changes where possible, and hands over explicit follow-up actions.
---

# Boilerplate Sync

## Purpose

Bring this customer infrastructure repository up to a tagged release of
`dasmeta/boilerplate-infrastructure`. Only boilerplate-owned files change.
Customer-owned files are never overwritten. The result is one PR that a person
reviews and merges, plus an explicit list of follow-up actions. Nothing is
planned or applied.

For an onboarding update, follow the [customer onboarding sequence](../../docs/runbooks/boilerplate-sync.md#customer-onboarding).
Use this skill for the sync step only. Hand off to bootstrap, connector
verification and the assessment under their own approvals.

## Always use the release you sync to

The local copy of this skill, the runbook, and the script may be older than
the release. Before doing anything else:

1. Find the target release: the one the user names, otherwise the latest
   semantic-version tag (`git ls-remote --tags
   https://github.com/dasmeta/boilerplate-infrastructure.git`).
2. Clone it outside this repository:

   ```bash
   git clone --quiet --branch <release> \
     https://github.com/dasmeta/boilerplate-infrastructure.git "$TMPDIR/boilerplate"
   ```

3. Follow `$TMPDIR/boilerplate/docs/runbooks/boilerplate-sync.md` and run
   `$TMPDIR/boilerplate/scripts/sync/boilerplate-sync.sh` from that clone. If
   that release's runbook differs from this skill, the runbook wins.

## Rules

- Show the report before writing anything. Pass the same `--to <release>` to
  the report and to `--apply`, so what is applied is what the user saw.
- If `--detect` is inconclusive, ask the user for the starting release.
- Local changes: let the script merge them. Tell the user which files were
  auto-merged. For conflict markers or files that need a decision (including
  the repository's own CI pipeline and paths under a symlinked folder),
  propose a resolution and let the user accept it; do not guess silently.
  Re-run with the same `--to` and `--keep-local` or `--take-upstream` until
  `pending_decisions` in `.boilerplate-sync.json` is empty.
- Never write `WORKSPACE.md`, `metacloud.yaml`, `config/`, `README.md`, or the
  root IaC trees except for a change the user approved.
- Never edit generated output, never plan or apply, and never merge the PR.
- Never copy secrets or customer data in either direction.

## Use what the sync brought

Right after `--apply`, re-read `AGENTS.md`, `AI-INDEX.md`, and the skills
under `skills/` in this repository; they may be new or changed. Then:

- Tell the user which skills and instructions are new or changed (compare with
  the release notes and the report).
- Use them for the rest of this session. For example, carry out a bootstrap
  follow-up with the just-synced `skills/infrastructure-bootstrap/SKILL.md`,
  not from memory or an older copy.
- If your assistant only loads skills when a session starts, say so and tell
  the user to start a new session in this repository before using the new
  skills by name. Until then, read the `SKILL.md` file directly and follow it.

## Follow-up actions

The report ends with **FOLLOW-UP ACTIONS** (also saved in
`.boilerplate-sync.json`). Each is marked *before merge* or *after merge*.
For example, a repository that predates the root contract must be onboarded
with the `infrastructure-bootstrap` skill before the sync PR can pass its
tests. Put them in the PR body under "Follow-up actions", and end your answer
to the user by listing every one explicitly, in order, with its timing.

## First sync

A repository without this skill gets it from its first sync. Paste this once
in that repository:

> Sync this repository with the DasMeta boilerplate: clone the latest release
> of `https://github.com/dasmeta/boilerplate-infrastructure` outside this
> repository, then follow that clone's `skills/boilerplate-sync/SKILL.md`
> against this repository.

After that, "sync with boilerplate" is enough.

## Report

Finish with: from and to release, updated, deleted, auto-merged and kept
files, validation results, the PR link, and the follow-up actions.
