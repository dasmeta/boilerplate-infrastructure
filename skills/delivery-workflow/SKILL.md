---
name: delivery-workflow
description: Use to run an infrastructure change end to end from a Jira ticket to verified, documented closure, with risk-based controls, one Announcement change record, and an evidence package. Wraps infra-execution for the edit and apply steps.
---

# Delivery Workflow

## Purpose

One standard path from "someone asks for an infrastructure change" to "it is
done, verified, and documented". AI does the routine work; people make the
decisions. Small changes stay fast; risky ones get more care. Rationale, gaps,
and record roles are in the boilerplate repository's
[delivery platform plan](https://github.com/dasmeta/boilerplate-infrastructure/blob/main/docs/plans/DMVP-10650-delivery-platform-planning.md).

This skill sequences the work. The YAML edit, validation, generation, and
apply steps follow `skills/infra-execution/SKILL.md` and the selected driver
runbook. Announcement tracking follows the "Delivery change tracking" section
of `docs/runbooks/bootstrap-customer-context.md`. This skill does not replace
either. Apply the `infra-execution` stop rules to the scope, management
planes, access, and approvals required to execute the change. Handle
Announcement tracking gaps through the retry process below.

**Current use: PoC only.** Use this workflow for the agreed PoC paths until the
delivery team decides the conditions for routine customer use. Open items: the
customer-data binding, credential model, baseline, and per-assistant
validation (see "Implementation status" in the plan linked above).

## Optional design rehearsal

For Solutions, playbooks and module instructions, follow the [delivery handoff](solution-handoff.md)
when preparing inputs and checking the resulting plan.

For an explicitly requested Spec Kit rehearsal, use the
[delivery adapter](../../scripts/delivery/README.md) from requirements through
independent design review. Resolve ticket context, scope, target and existing approvals within the same requirements session before the planner.
Return the first unresolved owner question and pause on missing requirements
or approval. A valid blocked design can receive diagnostic reviews only.
End the rehearsal before implementation. Keep the normal delivery path unchanged.

## Rules that always apply

- Start from a Jira ticket. Jira is the index of the change; it links to the
  real evidence and does not replace it.
- Each change carried out through this repository has one published
  Announcement linked to the ticket as its operational history, including
  changes that need no customer notice. Publishing or updating that record is
  not sending a message, not approval, and not validation.
- Approval is of the YAML/Terraform code change in the PR, for its stated
  scope and environment. There is no separate Terraform plan approval: the
  executor reviews the plan output before apply and confirms it makes only the
  intended change and breaks nothing. If merging triggers an apply, the
  executor reviews the plan before merging. AI instructions are not
  enforcement. Do not use or request new AI production access for this
  workflow.
- The executor of an Elevated or Critical change is never its only approver.
- Silence, a missing response, a record status, or "deployed successfully" is
  never approval or validation.
- Never put secrets, customer inventory, or personal data in tickets,
  Announcements, or evidence. No customer-data rule for model use is bound yet
  (G-04): send the model only the minimum non-secret evidence the task needs,
  and ask the customer-data owner when unsure.

## Steps

1. **Ticket and change record.** Confirm the ticket states outcome,
   environment, and owner. Once it is prioritized and has a usable expected
   window (a tentative one qualifies), save the opening event and use the
   approved `delivery-change-announcement` skill from the pinned Infra
   Governance release to sync it. Every later step saves its outcome through
   the same journal and syncs it to the same published record.
   Name the assistant session `<customer> | <ticket key> | <short
   description>` so it is easy to find across customers and tickets. Set the
   title where the assistant allows it; otherwise tell the user the title to
   set (in Claude Code, `/rename`).
2. **Diagnose.** Run `ruby scripts/bootstrap/delivery-bindings.rb --scope
   SCOPE` to locate the bound request, service inventory, declared and
   observed versions, release checks, Announcement destination, and
   infrastructure docs. Gather facts read-only from those sources. Report
   gaps; do not guess. If no change is needed, record the finding and hand off.
3. **Rate risk.** Rate each aspect `None`, `Low`, `Medium`, or `High` with a
   one-line reason, then set the level (below).
4. **Plan.** List the YAML edits, steps, and recovery path. New components use
   the newest compatible module release, not a version copied from an older
   setup. For module upgrades, use the module maintainers' tested guidance for
   the applicable versions, assess it against the target environment, record
   any deviation, and link the guidance from the Announcement.
5. **Prepare validation.** Find existing tests and checks and where they run.
   Record gaps. Agree the evidence that shows the result is satisfactory.
   If a required test is missing or failing, exactly one applies before
   execution: an approved alternative validation, explicit risk acceptance by
   someone authorized for that level, or the change is blocked.
6. **Approve and communicate.** Apply the approval and customer-communication
   rule for the level (below). Record the approval (see "Approval record") and
   any internal or customer communication in the Announcement. Sending
   messages follows the communication workflow.
7. **Execute** through the selected driver, within the approved scope. The
   executor reviews the Terraform plan before apply (see "Plan review").
   Record the start and result of each attempt.
8. **Verify.** Check that the service works, not only that the apply passed.
   If it does not, recover (below).
9. **Document.** Record the verified outcome in the Announcement. Update the
   customer's infrastructure documentation and component status from the
   verified actual outcome, including partial changes and failures. Name an
   owner for any documentation gap.
10. **Close.** Complete the evidence package and link follow-up tickets for
    remaining risks.

**Announcement problems.** If a write fails or the
`announcement_destination` binding is missing, pending, or read-only, keep
the stage event in the journal and continue delivery under the existing
execution, approval, validation, and communication rules. Route any binding
gap to its owner and use the destination once its update authority is
verified. Retry sync at the next step, on resume, or at closeout. Record
unresolved sync on the Jira ticket.

## Plan review

The executor manually reviews the Terraform plan before every apply, and
before merging when the merge triggers an apply. The plan must make only the
change the ticket asks for and break nothing else. There is no separate plan
approval by another person.

**Optional AI plan review.** When a Terraform Cloud token is available in the
executor's environment (for example `TF_TOKEN_app_terraform_io`, or the
`credentials` block in the Terraform CLI configuration), the assistant also
reviews the plan:

1. Fetch the plan for the run of the affected workspace (the speculative plan
   on the PR, or the run for the merged revision) through the Terraform Cloud
   API or `terraform show -json`.
2. Compare every resource change with the ticket's intended outcome, the
   approved YAML diff, and the risk ratings.
3. Report: changes that match the ticket; unexpected changes (other resources,
   replacements, deletions, drift); and risky actions (replace or destroy of
   stateful resources, IAM, network, or data changes).
4. Record the result in the ticket status and the Announcement.

The AI review supplements the executor's review and never replaces it or
counts as approval. Stop and ask the executor when the review finds an
unexpected replace or destroy. Use a token limited to reading runs and plans
where the platform allows; never print, log, or commit it. Without a token,
skip the AI review and say so.

## Resume

Keep one status comment on the Jira ticket and update it after each step:
current step, what is done (with links), what remains, the next action, and
any open gap. The ticket, its Announcement, and the PR are the checkpoint, so
work can resume in a new session or with another assistant.

When the user says "continue" or returns to the ticket, read that status
comment, the delivery journal, the Announcement history, and the PR and run
state first. Start with
a short recap (done, remaining, next step) and confirm the actual remote state
before acting on it. Do not rely on chat history alone.

## Approval record

Until a format is agreed (G-02), record approval as a Jira comment on the
ticket, linked from the Announcement:

```text
Approval: <approved | rejected>
Approver: <name>, <role>
Time: <date and time with timezone>
Level: <Standard | Elevated | Critical>
Environment and scope: <environment, stacks or units>
Change: <PR link and commit>
Conditions: <window, stop conditions, or none>
```

A PR approval by the reviewer is enough at Standard. Before executing an
Elevated or Critical change, the executor checks that the approver holds the
approver role for that level (a named change approver for the customer and
scope, as recorded in Jira or the customer's approval binding) and is not the
executor. If not, stop and ask for the right approver.

## Non-production then production

A typical upgrade goes to non-production first, then production.

- One ticket may cover both environments, or the team may use one per
  environment. Either way, each environment rollout is its own change: its
  own expected window, Announcement, risk level, approval, and results.
- Non-production is usually Standard. Production is rated separately and is
  often Elevated.
- The production plan links the non-production PR, run, verification result,
  and Announcement as evidence. A problem found in non-production is fixed
  and re-verified there before production proceeds.

## Risk levels

Aspects: availability, performance, security, cost, data.

- **Standard:** no aspect above `Low`, and either non-production, or
  production with an easy, tested rollback.
- **Elevated:** any aspect `Medium`, or a production change that does not meet
  every Standard condition.
- **Critical:** any aspect `High`, a hard or slow rollback, or broad or unclear
  blast radius.

When in doubt, choose the stricter level. For each `Medium` or `High` aspect,
prepare:

| Aspect | What is assessed | Preparation when Medium or High |
| --- | --- | --- |
| Availability | Downtime, restarts, failover, blast radius | Maintenance window, Announcement, rollback trigger |
| Performance | Latency, throughput, capacity, scaling behaviour | Before/after metrics and the dashboards to watch |
| Security | Access, exposure, IAM, secrets, network paths | Security review of the diff; access checked after the change |
| Cost | Expected monthly cost change, new billable resources | Cost estimate in the plan; customer informed when material |
| Data | Loss, integrity, migration, backup/restore needs | Backup or snapshot before change; restore path confirmed |

| Level | Approval | Customer communication | Validation | Evidence |
| --- | --- | --- | --- | --- |
| Standard | Reviewer approves the PR | None, unless customer-visible | Existing checks or a recorded alternative | Core package |
| Elevated | Named approver approves the PR, separate from executor | Customer notice before and after, recorded in the Announcement | Agreed checks per `Medium` aspect; rollback trigger defined | Core plus aspect evidence |
| Critical | Named approver plus customer agreement where bound; separate executor | Customer notice with window, impact, and acknowledgement where required | Pre-production run where possible; checks per `Medium`/`High` aspect; stop conditions | Full package plus recovery rehearsal or justification |

## Recovery

When verification fails or the outcome is unknown, record exactly one, in the
ticket and the Announcement:

- **Rolled back:** previous state restored and verified. Record cause; replan
  or close as not delivered.
- **Rolled forward:** fix applied on top. Same approval level again if the plan
  changed materially.
- **Manually repaired:** fixed outside IaC. Reconcile IaC with actual state and
  record the drift.
- **Partial or unknown:** stop further changes. Establish actual state from
  provider and IaC run evidence before any retry.
- **Escalated:** hand to the accountable owner with reapproval before more
  changes.
- **Failed:** terminal state. Record it, escalate, and open a follow-up ticket.

## Incident variant

Investigation and containment that does not change production start
immediately. Any production change needs human authorization first (a named
backup approver when the primary is unavailable) and a minimum incident
record: ticket, affected service and environment, proposed action, approver,
and time. Complete the rest of the evidence package afterwards.

## Evidence package

Link, do not paste:

- approved plan, risk level, aspect ratings;
- approver identity, decision, and time;
- Announcement with change history, communications, and acknowledgement where
  required;
- PR and commit;
- IaC run and executing identity;
- test and check results (a comment saying "tests passed" is not evidence);
- service-health verification;
- recovery result, if any;
- updated documentation;
- remaining risks and follow-up tickets.

## Report

Finish with the `infra-execution` completion report plus: risk level and
aspect ratings, approval record, Announcement link and any unresolved write
gap, validation outcome and any accepted gap, recovery outcome, evidence
package links, and documentation updated.
