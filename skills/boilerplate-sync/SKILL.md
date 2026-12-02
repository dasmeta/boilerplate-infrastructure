---
name: boilerplate-sync
description: Use when the user asks to sync, update, or upgrade this customer infrastructure repository with the DasMeta boilerplate (for example "sync with boilerplate"). Brings boilerplate-owned files to a tagged release as one reviewed PR without touching customer-owned files.
---

# Boilerplate Sync

## Purpose

Bring this customer infrastructure repository up to a tagged release of
`dasmeta/boilerplate-infrastructure`. Only boilerplate-owned files change.
Customer-owned files are never overwritten. The result is one PR that a person
reviews and merges. Nothing is planned or applied.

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

- Show the report before writing anything.
- Ask the user about every conflict (keep local or take the release) and every
  change to a customer-owned file. Never decide those alone.
- Never write `WORKSPACE.md`, `metacloud.yaml`, `config/`, `0-accounts/`,
  `1-environments/`, or `2-products/` except for a migration the user approved.
- Never edit generated output, never plan or apply, and never merge the PR.
- Never copy secrets or customer data in either direction.

## First sync

A repository without this skill gets it from its first sync. Paste this once
in that repository:

> Sync this repository with the DasMeta boilerplate: clone the latest release
> of `https://github.com/dasmeta/boilerplate-infrastructure` outside this
> repository, then follow that clone's `skills/boilerplate-sync/SKILL.md`
> against this repository.

After that, "sync with boilerplate" is enough.

## Report

Finish with: from and to release, updated and deleted files, conflicts and
their resolution, migrations applied, validation results, and the PR link.
