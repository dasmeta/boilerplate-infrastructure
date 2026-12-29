# Derive a Change Set from a reusable Solution

Use this path for Solution-backed requests in the delivery PoC. Start from
the approved intent, the Solution README at a trusted revision, the scoped
customer fork and applicable policy. Use existing artifacts and one plan.

## Resolve context before handoff

1. Read the Solution's supported outcomes, customer choices and exclusions.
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

## Check the plan

Use the existing planner. For each behavior-affecting choice show the target
fact, applicable rule and resulting action in the plan. Derive names, select
covered variants and compose only where interaction, ordering and recovery
are supported. For example, reuse shared hosting only when compatibility,
authority and preservation of existing consumers are demonstrated.

If the method requires a new engineering decision, record the unmet outcome,
constraint, evidence, affected Changes and acceptance test for Solution
Development. Keep the aggregate blocked. Independent work may still be
drafted. Recheck a supplied fix against the original requirement.

## Review and execution boundary

Review the exact plan independently. A rehearsal ends at design review.
In the authorized delivery path, check implementation and plan against
the reviewed scope. Reopen design for new behavior. Revalidate changed
inputs and approvals before execution. Retain human PR approval, executor
plan review, risk-based separation and customer agreement where required.
Verify the original service outcome, unaffected consumers and recovery
evidence per target before closing. Report inconclusive results as open.
