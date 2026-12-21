#!/bin/bash
# Real Spec Kit preset, hooks and runner. Replace only the model for deterministic probes.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir -p bin input/{evidence,change-delivery-planner,jira-ticket-requirement-authoring}
echo '{"key":"EX-12","description":"Test request"}' > input/ticket.json
echo '{"repository":"example/iac","revision":"123","target":"lab"}' > input/context.json
for skill in input/*-*; do echo fixture > "$skill/SKILL.md"; done
cat > bin/codex <<'PY'
#!/usr/bin/env python3
import json, sys, pathlib
p = pathlib.Path
stage = sys.argv[-1].split(': ')[-1]
assert p('ticket.json').exists() and p('stage.md').exists()
assert not p('ledger').exists() and not p('intake.json').exists()
assert p('jira-ticket-requirement-authoring').exists() == (stage == 'requirements')
assert p('change-delivery-planner').exists() == (stage == 'design')
assert p('design.json').exists() == (stage in ['technical','security','performance','cost','risk'])
blocked = stage == 'design'
p(sys.argv[sys.argv.index('--output-last-message')+1]).write_text(json.dumps(
    dict(report='test evidence', verdict='BLOCK' if blocked else 'PASS',
         question='', gaps=['missing evidence'] if blocked else [])))
PY
chmod +x bin/codex
export PATH="$tmp/bin:$PATH"
runner="$root/scripts/delivery/workflow.py"
pause() {
    local code=0
    python3 "$runner" "$@" || code=$?
    test "$code" = 2
}
pause start input run
test ! -e run/results/design.json
test ! -e run/ledger/intake.json
test "$(find run/sessions -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 1
hash=$(shasum -a 256 run/ledger/requirements.json | cut -d' ' -f1)
printf '{"ticket":"EX-12","approver":"fixture","time":"fixture","reference":"test","receipt":"%s"}' "$hash" > run/approval.json
pause resume run
test "$(find run/sessions -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 7
grep -q BLOCK run/results/decision.json
for dimension in technical security performance cost risk; do
    grep -q PASS "run/results/$dimension.json"
done
cd run
echo '{}' > results/design.json
if python3 workflow.py step technical 2> err; then exit 1; fi
grep -q 'Stale design' err
echo 'PASS approval, resume, isolated diagnostics, blocked aggregate and stale input'
