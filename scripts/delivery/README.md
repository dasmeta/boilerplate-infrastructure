# Delivery rehearsal

Run this opt-in adapter from a trusted boilerplate checkout with Python 3.10+,
Spec Kit CLI 1.2.4 and authenticated Codex CLI. It uses the model service.
Use a private directory outside the checkout. Supply only authorized, sanitized
materials. Neither the ticket nor the design grants permission to apply changes.

Prepare INPUT with these entries.

- `ticket.json` contains the Jira key, summary, description, status, revision
  or updated timestamp, labels, parent context if applicable and approval evidence.
- `context.json` contains repository, revision and target.
- `jira-ticket-requirement-authoring/` and `change-delivery-planner/` contain
  trusted skill snapshots with their local references. Use the planner at
  infra-governance revision `26dc15000d2755c485b8de214c0187e86136522e`.
  The runner checks the pinned SHA-256 of scripts/check_result.py before
  executing it. Review checker upgrades before changing this pin.
- `evidence/` contains relevant IaC, module and playbook sources for design.
  Optional INPUT/snapshots.json maps trusted source URLs to objects keyed by
  full commit with a directory relative to evidence/ as each value. Verify
  snapshots independently before starting. An absent map trusts no references.
  Keep the evidence directory empty when only testing requirements. Omit previous plans and answers for blind runs.

```sh
python3 scripts/delivery/workflow.py start INPUT NEW_RUN
python3 scripts/delivery/workflow.py resume NEW_RUN
```

The requirements worker reads the ticket and target directly, resolves scope and prior approvals, and refines requirements in one session. There is one handoff to design. Start a fresh run for inputs from older presets.

The wrapper installs a local preset and runs Spec Kit shell steps. Each worker
gets a fresh ephemeral read-only Codex session, a stage template and selected
inputs. Workers share no conversation. This is context separation within one
operator account. It does not isolate hostile code. Keep private logs and
session outputs outside Git. Session hooks bind file hashes to dependency
receipts. Inspect results/ and ledger/ in the run directory.

Exit 2 means a delivery pause, even when Spec Kit completed its commands.
Exit 0 means ready for human design review. Other failures require investigation.
No worker edits Jira, grants access, implements or deploys.

For blocked requirements, ask the first question, resolve material decisions
through the Jira authoring skill and start a new run with the revised snapshot.
Keep the earlier attempt. For a complete PASS, verify that an existing approval
covers the exact requirements or obtain approval for the delta. Only then
record `approval.json` in the run directory with ticket, approver, time,
reference and receipt (the printed SHA-256 of ledger/requirements.json).
Resume to reuse verified stages. This operator attestation is a rehearsal
control. It does not authenticate approvers or replace production authorization.

Each design attempt gets a fresh UUID, UTC start time and input digest
covering the pinned inputs, requirements receipt and approval. The runner
writes the worker report and semantic index under packages/ and binds the
plan and package hashes. The experimental planner checker must agree with
the worker. Exit 0 permits review only. Exit 1 permits diagnostics on a
blocked draft. Exit 2, unknown exits and conflicting verdicts stop dispatch.
The model supplies no authority. A second independent target still needs to
pass without prompt tuning.

Resume only after the previous process has stopped. If a result has no
receipt, preserve it as a ledger/*.orphan file and rerun that stage with a
fresh attempt. Keep the old package and logs. A stale completed receipt
requires investigation. Start a fresh run when upgrading the runner.

A valid blocked design still gets five independent diagnostic reviews.
A stale or malformed handoff halts dispatch. The aggregate preserves any block.
Run `bash tests/test-delivery-rehearsal.sh` to exercise these controls using
real Spec Kit and a stand-in model. Public CI uses a checker protocol double
in a temporary runner copy. For the cross-repository integration test set
`PLANNER_SKILL` to the absolute path of the pinned change-delivery-planner
skill. This exercises the real checker with the unchanged runner.
