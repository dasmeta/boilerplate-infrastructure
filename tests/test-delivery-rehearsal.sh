#!/bin/bash
# Real Spec Kit preset, hooks and runner. Set PLANNER_SKILL to run against the pinned private planner.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
mkdir -p bin input/{evidence,change-delivery-planner,jira-ticket-requirement-authoring}
echo '{"key":"EX-12","description":"Test request"}' > input/ticket.json
echo '{"repository":"example/iac","revision":"123","target":"lab"}' > input/context.json
for skill in input/*-*; do echo fixture > "$skill/SKILL.md"; done
runner="$root/scripts/delivery/workflow.py"
if [[ -n "${PLANNER_SKILL:-}" ]]; then
    cp -R "$PLANNER_SKILL/." input/change-delivery-planner/
else
    # CI has no private repo access. Pin a protocol double in a disposable runner.
    cp -R "$root/scripts/delivery" harness
    runner="$tmp/harness/workflow.py"
    mkdir -p input/change-delivery-planner/scripts
    checker=input/change-delivery-planner/scripts/check_result.py
    cat > "$checker" <<'PY'
import json, pathlib, sys
pkg = pathlib.Path(sys.argv[1])
index = json.loads((pkg / 'design-result.json').read_text())
assert json.loads(pathlib.Path(sys.argv[2]).read_text()) == {}
assert json.loads(pathlib.Path(sys.argv[3]).read_text())['attempt'] == index['attempt']
if index['changes'][0]['references']:
    sys.exit(2)
print(index['readiness'])
sys.exit(int(index['readiness'] == 'blocked'))
PY
    python3 - "$runner" "$checker" <<'PY'
import hashlib, pathlib, re, sys
runner, checker = map(pathlib.Path, sys.argv[1:])
pin = hashlib.sha256(checker.read_bytes()).hexdigest()
runner.write_text(re.sub(r"CHECKER_SHA256 = '[a-f0-9]+'", f"CHECKER_SHA256 = '{pin}'", runner.read_text()))
PY
fi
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
import os
mode = os.environ.get('DESIGN_MODE', 'blocked')
answer = dict(report='test evidence', verdict='PASS', question='', gaps=[])
if stage == 'design':
    blocked = mode in ('blocked', 'mismatch')
    if mode == 'blocked':
        answer.update(verdict='BLOCK', gaps=['missing evidence'])
    answer['report'] = '| Readiness | ' + ('Not Ready' if blocked else 'Ready') + ' |\nC1 G1'
    answer['design_index'] = json.dumps(dict(
        version=1, stage='design', ticket='EX-12',
        readiness='blocked' if blocked else 'ready_for_review',
        blockers={'G1':'missing evidence'} if blocked else {}, references={},
        changes=[dict(id='C1', target='lab', blockers=['G1'] if blocked else [],
                      references=['missing'] if mode == 'invalid' else [])]))
p(sys.argv[sys.argv.index('--output-last-message')+1]).write_text(json.dumps(answer))
PY
chmod +x bin/codex
export PATH="$tmp/bin:$PATH"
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
# Exercise the valid exit-0 path in a separate disposable checkpoint.
cp -R run ready
(
    cd ready
    DESIGN_MODE=ready python3 -B workflow.py step design
    python3 -B - <<'PY'
import workflow as w
assert w.verify('design')['verdict'] == 'PASS'
row = w.read(w.receipt('design'))
attempt, pkg = w.design_files(row)
(pkg / 'rollback.md').write_text('late edit')
try:
    w.verify('design')
except SystemExit as exc:
    assert 'Stale design package' in str(exc)
else:
    raise AssertionError('accepted changed package')
PY
)
# Interrupt after the design result was persisted but before its receipt.
(
    cd run
    python3 -B - <<'PY'
import workflow as w
send = w.event
def interrupt(row, phase):
    if phase == 'after':
        raise InterruptedError
    send(row, phase)
w.event = interrupt
try:
    w.step('design')
except InterruptedError:
    assert w.result('design').exists() and not w.receipt('design').exists()
else:
    raise AssertionError('expected interruption')
PY
    for mode in mismatch invalid; do
        if DESIGN_MODE="$mode" python3 -B workflow.py step design 2> err; then exit 1; fi
        grep -q "Planner rejected design" err
        test ! -e ledger/design.json
    done
    test ! -e results/technical.json
)
pause resume run
test "$(find run/sessions -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 10
test "$(find run/ledger -name '*.orphan' | wc -l)" -eq 1
grep -q BLOCK run/results/decision.json
for dimension in technical security performance cost risk; do
    grep -q PASS "run/results/$dimension.json"
done
cd run
cp approval.json approved-copy.json
echo ' ' >> approval.json
if python3 -B workflow.py step technical 2> err; then exit 1; fi
grep -q 'Stale design' err
mv approved-copy.json approval.json
echo '{}' > results/design.json
if python3 workflow.py step technical 2> err; then exit 1; fi
grep -q 'Stale design' err
echo 'PASS approval, resume, isolated diagnostics, blocked aggregate and stale input'
