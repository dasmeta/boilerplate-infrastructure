#!/usr/bin/env bash
# Sync boilerplate-owned files in a customer repository from a tagged
# boilerplate release. Customer-owned files are never written.
#
# Default is a dry-run report. --apply writes updates, merges local changes
# where possible, and records the release and the follow-up actions in
# .boilerplate-sync.json. See docs/runbooks/boilerplate-sync.md.
set -euo pipefail

DEFAULT_UPSTREAM="https://github.com/dasmeta/boilerplate-infrastructure.git"
VERSION_FILE=".boilerplate-sync.json"

# Boilerplate-owned paths (prefix match on directories ending with "/").
UPSTREAM_PATHS=(
  AGENTS.md AI-INDEX.md CLAUDE.md .gitignore
  .agents/ .claude/skills skills/ schemas/ scripts/ tests/ templates/
  docs/runbooks/ docs/migrations/
  .github/workflows/template-contract.yml .gitlab-ci.yml bitbucket-pipelines.yml
)
# Customer-owned files whose upstream changes need a person's migration.
# Root IaC trees are customer-owned too, but upstream only holds examples there.
MIGRATION_PATHS=(WORKSPACE.md metacloud.yaml config/)
# Files where conflicting local and upstream lines are both kept.
UNION_MERGE_FILES=(.gitignore .dockerignore .terraformignore .helmignore)
# Files the repository must have before the template tests can pass.
CONTRACT_FILES=(WORKSPACE.md config/customer-context.yaml config/standards-binding.yaml config/infrastructure-source-index.json)

usage() {
  cat <<'USAGE'
Usage: boilerplate-sync.sh [options]
  --target DIR          customer repository (default: .)
  --upstream URL|PATH   boilerplate repository (default: dasmeta/boilerplate-infrastructure, or $BOILERPLATE_UPSTREAM)
  --from TAG            release the repository was last synced from (default: from .boilerplate-sync.json)
  --to TAG              release to sync to (default: latest release tag)
  --detect              suggest the closest release for a repository with no recorded version, then exit
  --keep-local PATH     keep the local file instead of merging (repeatable)
  --take-upstream PATH  take the release file instead of merging (repeatable)
  --diff                show the release-versus-local diff for each file that needs a decision
  --apply               write changes and record the release (default: report only)
  --allow-dirty         skip the clean-working-tree check
USAGE
}

fail() { printf 'ERROR: %s\n' "$1" >&2; exit "${2:-1}"; }

target="."
upstream="${BOILERPLATE_UPSTREAM:-$DEFAULT_UPSTREAM}"
from=""; to=""
detect=false; apply=false; allow_dirty=false; show_diff=false
keep_local=(); take_upstream=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) target="$2"; shift 2 ;;
    --upstream) upstream="$2"; shift 2 ;;
    --from) from="$2"; shift 2 ;;
    --to) to="$2"; shift 2 ;;
    --detect) detect=true; shift ;;
    --keep-local) keep_local+=("$2"); shift 2 ;;
    --take-upstream) take_upstream+=("$2"); shift 2 ;;
    --diff) show_diff=true; shift ;;
    --apply) apply=true; shift ;;
    --allow-dirty) allow_dirty=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; fail "unknown option: $1" ;;
  esac
done

command -v git >/dev/null || fail "git is required"
command -v jq >/dev/null || fail "jq is required"
target="$(CDPATH='' cd -- "$target" && pwd)"

if ! $allow_dirty && git -C "$target" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  test -z "$(git -C "$target" status --porcelain)" ||
    fail "working tree has uncommitted changes; commit or stash them first (or pass --allow-dirty)"
fi

workdir="$(mktemp -d "${TMPDIR:-/tmp}/boilerplate-sync.XXXXXX")"
trap 'rm -rf -- "$workdir"' EXIT
up="$workdir/upstream.git"
merged="$workdir/merged"
git -c init.defaultBranch=main clone --quiet --bare "$upstream" "$up" || fail "cannot clone upstream: $upstream"

release_tags() { git -C "$up" tag --list | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V; }
tag_commit() { git -C "$up" rev-parse --verify --quiet "refs/tags/$1^{commit}"; }

in_list() {
  local needle="$1"; shift
  local item
  for item in "$@"; do [[ "$item" == "$needle" ]] && return 0; done
  return 1
}

upstream_blob() { git -C "$up" rev-parse --verify --quiet "$1:$2" 2>/dev/null || true; }
upstream_mode() { git -C "$up" ls-tree "$1" -- "$2" | awk '{print $1}'; }

local_blob() {
  local path="$target/$1"
  if [[ -L "$path" ]]; then
    printf '%s' "$(readlink "$path")" | git hash-object --stdin
  elif [[ -f "$path" ]]; then
    git hash-object --no-filters -- "$path"
  fi
}

list_paths() { local ref="$1"; shift; git -C "$up" ls-tree -r --name-only "$ref" -- "$@"; }

if $detect; then
  best=""; best_score=-1
  printf 'Matching boilerplate-owned files per release:\n'
  while IFS= read -r tag; do
    score=0; total=0
    while IFS= read -r p; do
      total=$((total + 1))
      [[ "$(local_blob "$p")" == "$(upstream_blob "$tag" "$p")" ]] && score=$((score + 1))
    done < <(list_paths "$tag" "${UPSTREAM_PATHS[@]}")
    printf '  %-10s %s/%s\n' "$tag" "$score" "$total"
    if (( score >= best_score )); then best="$tag"; best_score=$score; fi
  done < <(release_tags)
  [[ -n "$best" ]] || fail "upstream has no release tags"
  printf 'Suggested --from: %s (confirm before syncing)\n' "$best"
  exit 0
fi

if [[ -z "$from" ]]; then
  [[ -f "$target/$VERSION_FILE" ]] ||
    fail "no $VERSION_FILE; run with --detect and confirm --from"
  from="$(jq -r '.release' "$target/$VERSION_FILE")"
  recorded_commit="$(jq -r '.commit' "$target/$VERSION_FILE")"
  [[ "$(tag_commit "$from")" == "$recorded_commit" ]] ||
    fail "release $from no longer points to recorded commit $recorded_commit; releases must be immutable"
fi
[[ -n "$to" ]] || to="$(release_tags | tail -1)"
tag_commit "$from" >/dev/null || fail "unknown release: $from"
to_commit="$(tag_commit "$to")" || fail "unknown release: $to"
[[ "$from" != "$to" ]] || { printf 'Already at %s; nothing to sync.\n' "$to"; exit 0; }

is_text_file() { [[ ! -s "$1" ]] || grep -Iq . "$1"; }

# Three-way merge of a locally changed file. Prints the outcome:
# merged | union | markers | manual. Merged content goes to $merged/<path>.
try_merge() {
  local p="$1" base_blob="$2" out="$merged/$1"
  local b="$workdir/base" n="$workdir/new" m="$workdir/mine"
  if [[ -L "$target/$p" || ! -f "$target/$p" ]] || [[ "$(upstream_mode "$to" "$p")" != 100* ]]; then
    echo manual; return
  fi
  if [[ -n "$base_blob" ]]; then git -C "$up" cat-file blob "$base_blob" > "$b"; else : > "$b"; fi
  git -C "$up" show "$to:$p" > "$n"
  cp "$target/$p" "$m"
  is_text_file "$b" && is_text_file "$n" && is_text_file "$m" || { echo manual; return; }
  mkdir -p "$(dirname "$out")"
  if git merge-file -p -L local -L "release $from" -L "release $to" "$m" "$b" "$n" > "$out" 2>/dev/null; then
    echo merged
  elif in_list "$(basename "$p")" "${UNION_MERGE_FILES[@]}"; then
    # Keep both sides, dropping repeated entries (comments and blank lines stay).
    git merge-file -p --union "$m" "$b" "$n" | awk '!(NF && $0 !~ /^#/ && seen[$0]++)' > "$out"
    echo union
  else
    git merge-file -p -L local -L "release $from" -L "release $to" "$m" "$b" "$n" > "$out" 2>/dev/null || true
    echo markers
  fi
}

updates=(); deletes=(); auto_merged=(); markers=(); manual=(); kept=(); current=()
while IFS= read -r p; do
  base="$(upstream_blob "$from" "$p")"
  new="$(upstream_blob "$to" "$p")"
  mine="$(local_blob "$p")"
  if [[ "$mine" == "$new" ]]; then
    current+=("$p")
  elif [[ "$mine" == "$base" ]] || in_list "$p" "${take_upstream[@]+"${take_upstream[@]}"}"; then
    if [[ -z "$new" ]]; then deletes+=("$p"); else updates+=("$p"); fi
  elif in_list "$p" "${keep_local[@]+"${keep_local[@]}"}"; then
    kept+=("$p")
  elif [[ -z "$new" ]]; then
    kept+=("$p")  # removed upstream but changed locally: keep and report
  else
    case "$(try_merge "$p" "$base")" in
      merged|union) auto_merged+=("$p") ;;
      markers) markers+=("$p") ;;
      *) manual+=("$p") ;;
    esac
  fi
done < <({ list_paths "$from" "${UPSTREAM_PATHS[@]}"; list_paths "$to" "${UPSTREAM_PATHS[@]}"; } | sort -u)

migrations=()
while IFS= read -r p; do [[ -n "$p" ]] && migrations+=("$p"); done \
  < <(git -C "$up" diff --name-only "$from" "$to" -- "${MIGRATION_PATHS[@]}")
notes=()
while IFS= read -r p; do [[ -n "$p" ]] && notes+=("$p"); done \
  < <(git -C "$up" diff --name-only --diff-filter=A "$from" "$to" -- docs/migrations/)

# Follow-up actions: "before merge" items block merging the sync PR;
# "after merge" items are done once it is merged. Add new detectable checks
# here, or ship a migration note (docs/migrations/<release>.md) for
# release-specific actions.
follow_ups=()
missing_contract=()
for f in "${CONTRACT_FILES[@]}"; do [[ -e "$target/$f" ]] || missing_contract+=("$f"); done
if [[ ${#missing_contract[@]} -gt 0 ]]; then
  follow_ups+=("before merge: onboard this repository with the infrastructure-bootstrap skill; it predates the root contract (missing ${missing_contract[*]}). The template tests fail until bootstrap is done.")
fi
for p in "${markers[@]+"${markers[@]}"}"; do
  follow_ups+=("before merge: resolve the conflict markers in $p (local and release $to changed the same lines)")
done
for p in "${manual[@]+"${manual[@]}"}"; do
  follow_ups+=("before merge: decide $p by hand (cannot be merged automatically); re-run with --keep-local or --take-upstream")
done
for p in "${auto_merged[@]+"${auto_merged[@]}"}"; do
  follow_ups+=("before merge: review the combined local and release changes in $p")
done
if [[ ${#missing_contract[@]} -eq 0 ]]; then
  for p in "${migrations[@]+"${migrations[@]}"}"; do
    follow_ups+=("before merge: review the release change to customer-owned $p and apply what fits, with the user's approval")
  done
fi
for p in "${notes[@]+"${notes[@]}"}"; do
  follow_ups+=("follow $p (its follow-up section says before or after merge)")
done

section() {
  local title="$1"; shift
  printf '\n%s (%s)\n' "$title" "$#"
  local item
  for item in "$@"; do printf '  %s\n' "$item"; done
}

printf 'Boilerplate sync %s -> %s (%s)\n' "$from" "$to" "${to_commit:0:12}"
section "Update" "${updates[@]+"${updates[@]}"}"
section "Delete" "${deletes[@]+"${deletes[@]}"}"
section "Auto-merged: local and release changes combined" "${auto_merged[@]+"${auto_merged[@]}"}"
section "Conflict markers written: needs resolution" "${markers[@]+"${markers[@]}"}"
section "Needs a decision: cannot be merged" "${manual[@]+"${manual[@]}"}"
section "Kept local" "${kept[@]+"${kept[@]}"}"
section "Customer-owned files changed in the release" "${migrations[@]+"${migrations[@]}"}"
section "Migration notes in this range" "${notes[@]+"${notes[@]}"}"
section "FOLLOW-UP ACTIONS" "${follow_ups[@]+"${follow_ups[@]}"}"

if $show_diff; then
  for p in "${auto_merged[@]+"${auto_merged[@]}"}" "${markers[@]+"${markers[@]}"}" "${manual[@]+"${manual[@]}"}"; do
    printf '\n--- %s: local (-) versus result (+)\n' "$p"
    if [[ -f "$merged/$p" ]]; then
      diff -u "$target/$p" "$merged/$p" || true
    else
      diff -u <(cat "$target/$p" 2>/dev/null || true) <(git -C "$up" show "$to:$p" 2>/dev/null || true) || true
    fi
  done
fi

$apply || { printf '\nReport only. Re-run with --apply to write changes.\n'; exit 0; }

write_release_file() {
  local p="$1" dest="$target/$1" mode
  mkdir -p "$(dirname "$dest")"
  mode="$(upstream_mode "$to" "$p")"
  rm -f -- "$dest"
  if [[ "$mode" == "120000" ]]; then
    ln -s "$(git -C "$up" show "$to:$p")" "$dest"
  else
    git -C "$up" show "$to:$p" > "$dest"
    [[ "$mode" == "100755" ]] && chmod +x "$dest"
  fi
  return 0
}

for p in "${updates[@]+"${updates[@]}"}"; do write_release_file "$p"; done
for p in "${deletes[@]+"${deletes[@]}"}"; do rm -f -- "$target/$p"; done
for p in "${auto_merged[@]+"${auto_merged[@]}"}" "${markers[@]+"${markers[@]}"}"; do
  cat "$merged/$p" > "$target/$p"
done

json_array() { printf '%s\n' "$@" | jq -R . | jq -s 'map(select(length > 0))'; }
jq -n --arg upstream "$upstream" --arg release "$to" --arg commit "$to_commit" \
  --arg from "$from" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --argjson kept "$(json_array "${kept[@]+"${kept[@]}"}")" \
  --argjson merged "$(json_array "${auto_merged[@]+"${auto_merged[@]}"}")" \
  --argjson follow "$(json_array "${follow_ups[@]+"${follow_ups[@]}"}")" \
  '{upstream: $upstream, release: $release, commit: $commit, previous_release: $from, synced_at: $at,
    kept_local: $kept, auto_merged: $merged, follow_ups: $follow}' \
  > "$target/$VERSION_FILE"
printf '\nApplied: %s updates, %s deletions, %s auto-merged, %s with conflict markers. Recorded %s in %s.\n' \
  "${#updates[@]}" "${#deletes[@]}" "${#auto_merged[@]}" "${#markers[@]}" "$to" "$VERSION_FILE"
if [[ ${#follow_ups[@]} -gt 0 ]]; then
  printf 'Tell the user every FOLLOW-UP ACTION above and list them in the PR.\n'
fi
