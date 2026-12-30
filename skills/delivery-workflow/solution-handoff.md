# Derive a Change Set from reusable instructions

Choose the smallest entry point that covers the approved outcome.

| Entry | Scope | Owner of missing rules |
| --- | --- | --- |
| Solution | Architecture and supported interactions | Solution Owner |
| Playbook | Repeatable operation, ordering and recovery | Topic Owner |
| Module instructions | Version-specific inputs and lifecycle | Module maintainer |

A standalone procedure or component change can start directly. Resolve
nested dependencies, verify immutable revisions and hashes, and block cycles
or conflicts. Check intent, applicability, context, inputs, preconditions,
constraints, instructions, dependencies, verification and recovery across the
selected sources. Apply the same customer policy and approvals for each path.

In the proposed customer YAML, select an entry_source from sources and bind
each Change to its source keys. A module-only request can omit both other
types. The rehearsal still requires its Markdown plan and JSON index. Direct
YAML ingestion remains a proposal.

## Resolve context before handoff

1. Read the selected source's supported outcomes, customer choices and exclusions.
   Compare them with the request. Return unresolved intent to its owner.
   Preserve the original acceptance criteria through verification.
2. Follow the [bootstrap bindings](../../docs/runbooks/bootstrap-customer-context.md#routine-upgrade-lookups)
   for the exact scope. Use the source index and declared IaC for desired
   state, bound inventory for ownership and authorized observations for
   actual state. A configured locator proves only where to look.
3. For each fact that affects behavior, retain the source, target, revision
   or observation time, freshness requirement and responsible owner. Compare
   declared and observed state. Stop affected work on missing, stale,
   ambiguous or conflicting mandatory evidence. Route binding defects to
   the fork owner and missing observations to the bound system owner.
4. Supply only authorized, sanitized inputs. In the [offline rehearsal](../../scripts/delivery/README.md)
   include the scope and sourced requirements in the ticket and context
   snapshots. The requirements worker cannot inspect the design evidence
   directory. Include pinned guidance, module sources, policy and target
   evidence for design. Resolve nested references through trusted snapshots
   and verify hashes. Never assume live connector access in the rehearsal.

## V1 proposal for aspect review

Check availability, performance, security, cost and data integrity/recovery
at each target. Compare pinned source findings with actual dependencies,
baseline, workload and window. Record exposure, evidence and missing controls
separately. Justify inapplicable aspects. Reassess combined effects even when
individual sources passed. Carry unresolved findings into implementation and
verification only where the gate permits deferral.

The technical reviewer checks composition and coverage. Security, performance
and cost reviewers examine their respective controls. The risk reviewer checks
availability, data recovery and residual risk across the change. Reuse
applicable findings while retaining independent review and human approvals.

## Check the plan

Use the existing planner. For each behavior-affecting choice show the target
fact, applicable rule and resulting action in the plan. Derive names, select
covered variants and compose only where interaction, ordering and recovery
are supported. For example, reuse shared hosting only when compatibility,
authority and preservation of existing consumers are demonstrated.

If the method requires a new engineering decision, record the unmet outcome,
constraint, evidence, affected Changes and acceptance test for the
owner of the missing rule above. Keep the aggregate blocked. Independent work may still be
drafted. Recheck a supplied fix against the original requirement.

## Review and execution boundary

Review the exact plan independently. A rehearsal ends at design review.
In the authorized delivery path, check implementation and plan against
the reviewed scope. Reopen design for new behavior. Revalidate changed
inputs and approvals before execution. Retain human PR approval, executor
plan review, risk-based separation and customer agreement where required.
Verify the original service outcome, unaffected consumers and recovery
evidence per target before closing. Report inconclusive results as open.
