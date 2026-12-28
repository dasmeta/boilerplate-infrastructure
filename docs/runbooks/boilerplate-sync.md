# Boilerplate Sync

Bring a customer infrastructure repository up to a tagged boilerplate release.
Only boilerplate-owned files are updated. Customer-owned files are never
written; release changes to them are listed for a person to apply. The result
is always one reviewed PR plus an explicit list of follow-up actions. Nothing
is planned or applied.

Ownership follows `docs/runbooks/template-fork-contract.md`. The exact path
lists are at the top of `scripts/sync/boilerplate-sync.sh`. `README.md` and the
root IaC trees are customer-owned.

**Licence gate.** Internal use can continue. Distribution to customers waits
for the repository licence and access decision (DMVP-10650 plan, P7).

## Customer onboarding

Use this sequence when updating a customer fork as part of onboarding.
The sync script handles only the repository update. A standalone
`sync with boilerplate` request starts at [Prompt](#prompt) and does not
authorize discovery, customer configuration changes or scans.

### Discovery

Work within the agreed customer scope. Use the Operations skills in several
passes, carrying forward confirmed facts and open questions.

1. **Customer Infrastructure Shallow Discovery** maps the customer's
   platforms, tools, repositories and account leads.
2. **Provider Account Discovery** reconciles provider and account identities
   against the **Discovery & Readiness (D&R) #44** scorecard.
3. **Outside-In Target Discovery** checks the customer's public targets.
   Reuse the provider step's result if it is current for the same customer,
   seeds and scope.

Feed new leads back into the next pass. Revisit changed evidence and unresolved
questions. Record any gaps and their owners. Start the sync when the customer
and fork are confirmed, and pause only the work that depends on missing evidence.

### IaC sync

1. **Sync with boilerplate** using the [release procedure](#steps) below.
   List the follow-up actions in the sync PR and flag which must happen before merge.
2. **Bootstrap** or refresh the fork with the synced
   [infrastructure-bootstrap skill](../../skills/infrastructure-bootstrap/SKILL.md).
   Confirm the proposal before writing customer bindings. If the fork lacks
   the root contract, complete bootstrap before merging the sync PR.
3. **Connector** — for CloudBrowser, follow the
   [MCP connector guide](https://cloudbrowser.dev/docs/mcp) and verify that
   a read resolves the intended customer within the approved scope. For
   another adapter, verify the equivalent binding.

### Scans

Once the customer scope, bindings and access are verified, use **Run Assessment**
(`run-assessment`) in the customer repository with **Security Setup & Operations Coverage v1**.
Return the assessment reference or the specific blocker to the onboarding
owner. Keep the result separate from D&R and the sync PR.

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
   version tags (`2.3.0`) and must never move.
3. **Find the current version.** If the repository has
   `.boilerplate-sync.json`, the script reads it. If not, run the script with
   `--detect` and confirm the suggested release with the user before using it
   as `--from`. If detect reports **Inconclusive** (no boilerplate-owned file
   matches any release), ask the user which release the repository started
   from; never guess.
4. **Report.** Run the script without `--apply`, pinned to the release from
   step 2, and show the user the result:

   ```bash
   "$TMPDIR/boilerplate/scripts/sync/boilerplate-sync.sh" --target . --to <release> [--from <release>] --diff
   ```

5. **Apply.** Re-run the same command with `--apply` (plus any `--keep-local`
   or `--take-upstream` choices the user made). `--apply` requires `--to`, so
   the applied release is the one previewed. The script records the release,
   commit, merged and kept files, follow-up actions, and any files still
   needing a decision (`pending_decisions`) in `.boilerplate-sync.json`.
   While decisions are pending, running the script again with the same
   `--to` resumes only those files; it does not report "Already at". The
   record is written to a temporary file and renamed into place; the script
   refuses to run if `.boilerplate-sync.json` is a symlink or folder.
6. **Use what arrived.** Re-read `AGENTS.md`, `AI-INDEX.md`, and `skills/`,
   tell the user which skills and instructions are new or changed, and use
   them for the rest of the session (for example, the synced
   `infrastructure-bootstrap` skill for a bootstrap follow-up). Assistants
   that load skills only at session start need a new session before the new
   skills can be invoked by name; until then read the `SKILL.md` directly.
7. **Validate.** Run `bash scripts/ci/run-template-tests.sh` and
   `meta validate-yaml --yaml-dir .`. A failure caused by a listed follow-up
   (for example missing bootstrap files) is expected until that follow-up is
   done; say so. Never edit generated output (`_metacloud.tf`, `_terraform/`,
   `_terragrunt/`).
8. **Open the PR.** Title `chore(<ticket>): sync boilerplate <from> to <to>`.
   In the body list the release and commit, updated, deleted, auto-merged and
   kept files, validation results, the release notes link, and a
   **Follow-up actions** section copied from the report.
9. **Hand over the follow-ups.** End by telling the user every follow-up
   action explicitly, in order, with when it must happen (before or after
   merging the sync PR). Do not bury them in the PR alone.

Rollback: revert the PR. That restores the previous files and the previous
recorded release.

## Local changes and conflicts

When a boilerplate-owned file was changed in the customer repository, the
script resolves it in this order and reports each outcome:

| Outcome | When | What happens |
| --- | --- | --- |
| Auto-merged | Local and release changes touch different lines | Both changes are combined (three-way merge against the previous release). Follow-up: review the result. |
| Auto-merged (union) | List files such as `.gitignore` change the same lines | Lines from both sides are kept. Follow-up: review the result. |
| Conflict markers | Other files change the same lines | The file is written with `<<<<<<<` markers. Follow-up before merge: resolve them. |
| Needs a decision | Binary files, symlinks, or files removed locally | Not written. Follow-up before merge: re-run with `--keep-local` or `--take-upstream`. |
| Needs a decision (CI pipeline) | The repository's own `bitbucket-pipelines.yml`, `.gitlab-ci.yml`, or `.github/workflows/template-contract.yml` differs from the release | Never merged automatically. Follow-up before merge: keep it, take the release, or combine by hand. |
| Needs a decision (symlinked folder) | A folder on the file's path is a symlink in the repository | Never written through, because the link could reach customer-owned files such as `config/`. Follow-up before merge: replace the link with a real folder or keep it, then re-run. |
| Kept local | `--keep-local`, or the release removed a locally changed file | Not written. Recorded in `kept_local`. |

The assistant reports every auto-merged file and never resolves conflict
markers on its own guess; it proposes a resolution for the user to accept.

## Follow-up actions

A sync can need work it cannot do itself. The script lists every such action
under **FOLLOW-UP ACTIONS**, marked *before merge* (blocks merging the sync
PR) or *after merge*, and records them in `.boilerplate-sync.json` under
`follow_ups` so a later session can pick them up.

Current checks:

| Check | Follow-up |
| --- | --- |
| Repository predates the root contract (missing `WORKSPACE.md` or `config/*`) | Before merge: onboard with the `infrastructure-bootstrap` skill. Template tests fail until then. |
| Conflict markers written | Before merge: resolve them. |
| File needs a decision (including CI pipelines and symlinked folders) | Before merge: keep local or take the release, then re-run with the same `--to`. |
| File auto-merged | Before merge: review the combined result. |
| Release changed a customer-owned file (`WORKSPACE.md`, `metacloud.yaml`, `config/`) | Before merge: review and apply what fits, with the user's approval. |
| Migration note in the release range | As the note's follow-up section states. |

### Adding a follow-up (boilerplate maintainers)

- **Release-specific action** (for example "add field X to
  `config/customer-context.yaml`" or "re-run bootstrap after upgrading"):
  add `docs/migrations/<release>.md` with a `## Follow-up` section that says
  what to do, *before merge* or *after merge*, and how to verify it. The
  script lists every note in the synced range.
- **Condition the script can detect** in any repository: add a check in the
  follow-up block of `scripts/sync/boilerplate-sync.sh`, add a case to
  `tests/test-boilerplate-sync.sh`, and add a row to the table above.

## Publishing a release (boilerplate maintainers)

- Tag a semantic version on `main` and publish GitHub release notes that say
  what changed for customer repositories. Never move or reuse a tag.
- Add a migration note when the release needs customer-side action (see
  above).

Never copy secrets, customer data, or customer-specific files toward the
boilerplate.
