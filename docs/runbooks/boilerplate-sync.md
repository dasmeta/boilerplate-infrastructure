# Boilerplate Sync

Bring a customer infrastructure repository up to a tagged boilerplate release.
Only boilerplate-owned files are updated. Customer-owned files are never
written; changes to them are listed for a person to apply. The result is
always one reviewed PR. Nothing is planned or applied.

Ownership follows `docs/runbooks/template-fork-contract.md`. The exact path
lists are at the top of `scripts/sync/boilerplate-sync.sh`.

**Licence gate.** Internal use can continue. Distribution to customers waits
for the repository licence and access decision (see the DMVP-10650 plan, P7).

## Prompt

In a customer repository that already has `skills/boilerplate-sync/`, tell
your assistant (Codex, Claude Code, Cursor):

> sync with boilerplate

The skill clones the target release and follows this runbook from it.

**First sync.** A repository without that skill gets it from its first sync.
Paste this once:

> Sync this repository with the DasMeta boilerplate: clone the latest release
> of `https://github.com/dasmeta/boilerplate-infrastructure` outside this
> repository, then follow that clone's `skills/boilerplate-sync/SKILL.md`
> against this repository.

Either way the assistant shows the report before applying anything, asks
about every conflict and every customer-owned migration, and opens one PR. It
does not merge, plan, or apply.

## Steps

1. **Start clean.** From an up-to-date default branch, create a branch such
   as `chore/boilerplate-sync-<release>`. The script refuses a dirty tree.
2. **Get the release.** Clone the boilerplate at the target release, so the
   script and its rules come from the release you sync to:

   ```bash
   git clone --quiet --branch <release> \
     https://github.com/dasmeta/boilerplate-infrastructure.git "$TMPDIR/boilerplate"
   ```

   Use the latest release unless the user names one. Releases are semantic
   version tags (`2.2.0`) and must never move.
3. **Find the current version.** If the repository has
   `.boilerplate-sync.json`, the script reads it. If not, run

   ```bash
   "$TMPDIR/boilerplate/scripts/sync/boilerplate-sync.sh" --target . --detect
   ```

   and confirm the suggested release with the user before using it as
   `--from`. A repository whose layout predates the current root contract
   (no `config/`, or YAML outside `0-accounts/`, `1-environments/`,
   `2-products/`) is onboarded with the `infrastructure-bootstrap` skill
   instead.
4. **Report.** Run the script without `--apply` and show the user the result:

   ```bash
   "$TMPDIR/boilerplate/scripts/sync/boilerplate-sync.sh" --target . [--from <release>] --diff
   ```

   - **Update / Delete:** boilerplate-owned files unchanged locally; safe to
     take.
   - **Conflict:** boilerplate-owned files changed in this repository. For
     each, show the diff and ask the user to keep the local file
     (`--keep-local PATH`) or take the release (`--take-upstream PATH`). Never
     decide alone.
   - **Customer-owned files changed upstream:** the template changed a file
     the customer owns. Read the matching migration note in
     `docs/migrations/` and propose the edit as a diff for the user to
     approve. Never copy the template file over the customer's.
5. **Apply.** Re-run with the agreed `--keep-local` / `--take-upstream`
   choices and `--apply`. The script writes the updates and records the
   release, commit, previous release, and kept-local files in
   `.boilerplate-sync.json`.
6. **Apply approved migrations** to customer-owned files by hand, only as the
   user approved them.
7. **Validate.** Run `bash scripts/ci/run-template-tests.sh` and
   `meta validate-yaml --yaml-dir .`. Never edit generated output
   (`_metacloud.tf`, `_terraform/`, `_terragrunt/`); if a driver needs it
   regenerated, follow the driver runbook.
8. **Open the PR.** Title `chore(<ticket>): sync boilerplate <from> to <to>`.
   In the body list the release and commit, updated and deleted files,
   conflicts and how each was resolved, migrations applied, validation
   results, and the release notes link. A person reviews and merges it.

Rollback: revert the PR. That restores the previous files and the previous
recorded release.

Never copy secrets, customer data, or customer-specific files toward the
boilerplate.

## Publishing a release (boilerplate maintainers)

- Tag a semantic version on `main` and publish GitHub release notes that say
  what changed for customer repositories. Never move or reuse a tag.
- When a release needs edits to customer-owned files (for example a new
  context field), add `docs/migrations/<release>.md` stating what to change,
  why, and how to verify it. The sync report lists these notes.
