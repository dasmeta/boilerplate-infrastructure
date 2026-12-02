#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
sync="$root/scripts/sync/boilerplate-sync.sh"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
g() { git -C "$1" -c user.name=test -c user.email=test@example.invalid "${@:2}"; }

# Upstream with releases 1.0.0 and 1.1.0.
up="$tmp/upstream"
mkdir -p "$up/skills/a" "$up/config" "$up/0-accounts" "$up/docs/migrations"
git init -q "$up"
printf 'agents line 1\nagents line 2\n' > "$up/AGENTS.md"
printf 'skill header\n\nskill body v1\n' > "$up/skills/a/SKILL.md"
echo 'old' > "$up/skills/a/OLD.md"
printf '.terraform\n' > "$up/.gitignore"
echo 'readme v1' > "$up/README.md"
echo 'ws' > "$up/WORKSPACE.md"
echo 'ctx v1' > "$up/config/customer-context.yaml"
echo '{}' > "$up/config/infrastructure-source-index.json"
echo 'std' > "$up/config/standards-binding.yaml"
echo 'example v1' > "$up/0-accounts/account.yaml"
g "$up" add -A && g "$up" commit -qm v1 && g "$up" tag 1.0.0

printf 'agents line 1 (release)\nagents line 2\n' > "$up/AGENTS.md"
printf 'skill header\n\nskill body v2\n' > "$up/skills/a/SKILL.md"
rm "$up/skills/a/OLD.md"
printf '.terraform\n_terraform/\n' > "$up/.gitignore"
echo 'readme v2' > "$up/README.md"
mkdir -p "$up/.claude" && ln -s ../skills "$up/.claude/skills"
echo 'ctx v2' > "$up/config/customer-context.yaml"
echo 'example v2' > "$up/0-accounts/account.yaml"
printf '# 1.1.0\n\n## Follow-up\n\nWhen: after merge.\n' > "$up/docs/migrations/1.1.0.md"
g "$up" add -A && g "$up" commit -qm v2 && g "$up" tag 1.1.0

# Customer repository from 1.0.0 with local edits:
# - skills/a/SKILL.md: different lines from the release -> clean merge
# - .gitignore: same line as the release -> union keeps both
# - AGENTS.md: same line as the release -> conflict markers
# - README.md and config: customer-owned, never written
fork="$tmp/fork"
git clone -q --branch 1.0.0 "$up" "$fork" 2>/dev/null
g "$fork" checkout -q -b main
printf 'skill header (customer)\n\nskill body v1\n' > "$fork/skills/a/SKILL.md"
printf '.terraform\n.env\n' > "$fork/.gitignore"
printf 'agents line 1 (customer)\nagents line 2\n' > "$fork/AGENTS.md"
echo 'customer readme' > "$fork/README.md"
echo 'customer ctx' > "$fork/config/customer-context.yaml"
g "$fork" commit -qam 'customer edits'

run() { "$sync" --target "$fork" --upstream "$up" "$@"; }
listed() { awk -v t="$1" 'index($0,t)==1{on=1;next} /^$/{on=0} on' "$2" | grep -Fq "$3"; }

run --detect | grep -Fq 'Suggested --from: 1.0.0' || fail 'detect did not suggest 1.0.0'
if run >/dev/null 2>&1; then fail 'sync without a recorded version must stop'; fi

run --from 1.0.0 > "$tmp/report"
listed 'Update' "$tmp/report" 'skills/a/' && fail 'merged skill must not be a plain update' || true
listed 'Delete' "$tmp/report" 'skills/a/OLD.md' || fail 'OLD.md not reported as delete'
listed 'Auto-merged' "$tmp/report" 'skills/a/SKILL.md' || fail 'SKILL.md not auto-merged'
listed 'Auto-merged' "$tmp/report" '.gitignore' || fail '.gitignore not union-merged'
listed 'Conflict markers' "$tmp/report" 'AGENTS.md' || fail 'AGENTS.md not reported with markers'
listed 'Customer-owned' "$tmp/report" 'config/customer-context.yaml' || fail 'config change not reported'
listed 'Customer-owned' "$tmp/report" '0-accounts' && fail 'example IaC must not be reported' || true
grep -Fq 'README.md' "$tmp/report" && fail 'README.md must not be boilerplate-owned' || true
listed 'FOLLOW-UP' "$tmp/report" 'resolve the conflict markers in AGENTS.md' || fail 'markers follow-up missing'
listed 'FOLLOW-UP' "$tmp/report" 'docs/migrations/1.1.0.md' || fail 'migration note follow-up missing'
listed 'FOLLOW-UP' "$tmp/report" 'infrastructure-bootstrap' && fail 'bootstrap follow-up must not appear' || true
grep -Fq 'agents line 1 (customer)' "$fork/AGENTS.md" && ! grep -Fq '<<<<<<<' "$fork/AGENTS.md" || fail 'report mode wrote a file'

run --from 1.0.0 --apply >/dev/null
grep -Fxq 'skill header (customer)' "$fork/skills/a/SKILL.md" || fail 'merge lost the local change'
grep -Fxq 'skill body v2' "$fork/skills/a/SKILL.md" || fail 'merge lost the release change'
grep -Fxq '.env' "$fork/.gitignore" && grep -Fxq '_terraform/' "$fork/.gitignore" || fail 'union lost a line'
grep -Fq '<<<<<<< local' "$fork/AGENTS.md" || fail 'conflict markers not written'
test ! -e "$fork/skills/a/OLD.md" || fail 'OLD.md not deleted'
test "$(readlink "$fork/.claude/skills")" = '../skills' || fail 'symlink not created'
grep -Fxq 'customer readme' "$fork/README.md" || fail 'README.md was written'
grep -Fxq 'customer ctx' "$fork/config/customer-context.yaml" || fail 'customer-owned config was written'
jq -e '.release=="1.1.0" and .previous_release=="1.0.0" and (.commit|length==40)
  and (.auto_merged|index(".gitignore")) and (.follow_ups|map(test("AGENTS.md"))|any)' \
  "$fork/.boilerplate-sync.json" >/dev/null || fail 'version file wrong'

g "$fork" add -A && g "$fork" commit -qm 'sync 1.1.0'
run | grep -Fq 'Already at 1.1.0' || fail 'recorded version not used'

# A repository without the root contract gets a bootstrap follow-up.
old="$tmp/old"
git clone -q --branch 1.0.0 "$up" "$old" 2>/dev/null
g "$old" checkout -q -b main
g "$old" rm -q -r WORKSPACE.md config && g "$old" commit -qm 'old layout'
"$sync" --target "$old" --upstream "$up" --from 1.0.0 > "$tmp/old-report"
listed 'FOLLOW-UP' "$tmp/old-report" 'infrastructure-bootstrap' || fail 'bootstrap follow-up missing'

# A moved release tag is refused.
g "$up" tag -f 1.1.0 1.0.0 >/dev/null
if run --to 1.0.0 >/dev/null 2>&1; then fail 'moved release tag must be refused'; fi

# A dirty working tree is refused.
echo dirty >> "$fork/skills/a/SKILL.md"
if run --from 1.0.0 >/dev/null 2>&1; then fail 'dirty tree must be refused'; fi

printf 'boilerplate sync tests passed\n'
