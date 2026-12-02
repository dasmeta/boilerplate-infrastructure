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
mkdir -p "$up/skills/a" "$up/config" "$up/docs/migrations"
git init -q "$up"
echo 'agents v1' > "$up/AGENTS.md"
echo 'skill v1' > "$up/skills/a/SKILL.md"
echo 'old' > "$up/skills/a/OLD.md"
echo 'readme v1' > "$up/README.md"
echo 'ctx v1' > "$up/config/customer-context.yaml"
g "$up" add -A && g "$up" commit -qm v1 && g "$up" tag 1.0.0

echo 'agents v2' > "$up/AGENTS.md"
echo 'skill v2' > "$up/skills/a/SKILL.md"
rm "$up/skills/a/OLD.md"
echo 'readme v2' > "$up/README.md"
mkdir -p "$up/.claude" && ln -s ../skills "$up/.claude/skills"
echo 'ctx v2' > "$up/config/customer-context.yaml"
echo 'add field x' > "$up/docs/migrations/1.1.0.md"
g "$up" add -A && g "$up" commit -qm v2 && g "$up" tag 1.1.0

# Customer repository started from 1.0.0, edited its README and its config.
fork="$tmp/fork"
git clone -q --branch 1.0.0 "$up" "$fork" 2>/dev/null
g "$fork" checkout -q -b main
echo 'customer readme' > "$fork/README.md"
echo 'customer ctx' > "$fork/config/customer-context.yaml"
g "$fork" commit -qam 'customer edits'

run() { "$sync" --target "$fork" --upstream "$up" "$@"; }

# Detect suggests the release the fork started from.
run --detect | grep -Fq 'Suggested --from: 1.0.0' || fail 'detect did not suggest 1.0.0'

# No recorded version and no --from: stop.
if run >/dev/null 2>&1; then fail 'sync without a recorded version must stop'; fi

# Report shows updates, delete, conflict, and migrations; writes nothing.
run --from 1.0.0 > "$tmp/report"
grep -Fq '  AGENTS.md' "$tmp/report" || fail 'AGENTS.md not reported as update'
grep -Fq '  skills/a/OLD.md' "$tmp/report" || fail 'OLD.md not reported as delete'
grep -A1 -F 'Conflict' "$tmp/report" | grep -Fq 'README.md' || fail 'README.md not reported as conflict'
grep -A1 -F 'migrate by hand' "$tmp/report" | grep -Fq 'config/customer-context.yaml' || fail 'config change not reported'
grep -A1 -F 'Migration notes' "$tmp/report" | grep -Fq 'docs/migrations/1.1.0.md' || fail 'migration note not reported'
grep -Fxq 'agents v1' "$fork/AGENTS.md" || fail 'report mode wrote a file'

# Apply with an unresolved conflict writes nothing.
rc=0; run --from 1.0.0 --apply >/dev/null 2>&1 || rc=$?
test "$rc" -eq 2 || fail "apply with conflicts should exit 2, got $rc"
grep -Fxq 'agents v1' "$fork/AGENTS.md" || fail 'apply with conflicts wrote a file'

# Apply, keeping the local README.
run --from 1.0.0 --keep-local README.md --apply >/dev/null
grep -Fxq 'agents v2' "$fork/AGENTS.md" || fail 'AGENTS.md not updated'
grep -Fxq 'skill v2' "$fork/skills/a/SKILL.md" || fail 'skill not updated'
test ! -e "$fork/skills/a/OLD.md" || fail 'OLD.md not deleted'
test "$(readlink "$fork/.claude/skills")" = '../skills' || fail 'symlink not created'
grep -Fxq 'customer readme' "$fork/README.md" || fail 'kept local README was overwritten'
grep -Fxq 'customer ctx' "$fork/config/customer-context.yaml" || fail 'customer-owned config was written'
jq -e '.release=="1.1.0" and .previous_release=="1.0.0" and .kept_local==["README.md"] and (.commit|length==40)' \
  "$fork/.boilerplate-sync.json" >/dev/null || fail 'version file wrong'

# Recorded version is used next time; already current.
g "$fork" add -A && g "$fork" commit -qm 'sync 1.1.0'
run | grep -Fq 'Already at 1.1.0' || fail 'recorded version not used'

# A moved release tag is refused.
g "$up" tag -f 1.1.0 1.0.0 >/dev/null
if run --to 1.0.0 >/dev/null 2>&1; then fail 'moved release tag must be refused'; fi

# Dirty working tree is refused.
echo dirty >> "$fork/AGENTS.md"
if run --from 1.0.0 >/dev/null 2>&1; then fail 'dirty tree must be refused'; fi

printf 'boilerplate sync tests passed\n'
