#!/usr/bin/env bash
# Sync boilerplate-owned files in a customer repository from a tagged
# boilerplate release. Customer-owned files are never written.
# Default is a dry-run report; --apply writes clean updates and records the
# synced release in .boilerplate-sync.json.
set -euo pipefail

DEFAULT_UPSTREAM="https://github.com/dasmeta/boilerplate-infrastructure.git"
VERSION_FILE=".boilerplate-sync.json"

# Boilerplate-owned paths (prefix match on directories ending with "/").
UPSTREAM_PATHS=(
  AGENTS.md AI-INDEX.md CLAUDE.md README.md .gitignore
  .agents/ .claude/skills skills/ schemas/ scripts/ tests/ templates/
  docs/runbooks/ docs/plans/ docs/requirements/ docs/migrations/
  .github/workflows/template-contract.yml .gitlab-ci.yml bitbucket-pipelines.yml
)
# Customer-owned paths: never written; upstream changes here are reported as
# migrations for a person to apply.
FORK_PATHS=(WORKSPACE.md metacloud.yaml config/ 0-accounts/ 1-environments/ 2-products/)

usage() {
  cat <<'USAGE'
Usage: boilerplate-sync.sh [options]
  --target DIR          customer repository (default: .)
  --upstream URL|PATH   boilerplate repository (default: dasmeta/boilerplate-infrastructure, or $BOILERPLATE_UPSTREAM)
  --from TAG            release the repository was last synced from (default: from .boilerplate-sync.json)
  --to TAG              release to sync to (default: latest release tag)
  --detect              suggest the closest release for a repository with no recorded version, then exit
  --keep-local PATH     resolve a conflict by keeping the local file (repeatable)
  --take-upstream PATH  resolve a conflict by taking the upstream file (repeatable)
  --diff                show the release-versus-local diff for each conflict
  --apply               write clean updates and record the release (default: report only)
  --allow-dirty         skip the clean-working-tree check
USAGE
}

fail() { printf 'ERROR: %s\n' "$1" >&2; exit "${2:-1}"; }

target="."
upstream="${BOILERPLATE_UPSTREAM:-$DEFAULT_UPSTREAM}"
from=""
to=""
detect=false
apply=false
allow_dirty=false
show_diff=false
keep_local=()
take_upstream=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) target="$2"; shift 2 ;;
    --upstream) upstream="$2"; shift 2 ;;
    --from) from="$2"; shift 2 ;;
    --to) to="$2"; shift 2 ;;
    --detect) detect=true; shift ;;
    --keep-local) keep_local+=("$2"); shift 2 ;;
    --take-upstream) take_upstream+=("$2"); shift 2 ;;
    --apply) apply=true; shift ;;
    --diff) show_diff=true; shift ;;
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
git clone --quiet --bare "$upstream" "$up" || fail "cannot clone upstream: $upstream"

release_tags() { git -C "$up" tag --list | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V; }
tag_commit() { git -C "$up" rev-parse --verify --quiet "refs/tags/$1^{commit}"; }

in_list() {
  local needle="$1"; shift
  local item
  for item in "$@"; do [[ "$item" == "$needle" ]] && return 0; done
  return 1
}

# Blob id of a path at a release, or empty when absent.
upstream_blob() { git -C "$up" rev-parse --verify --quiet "$1:$2" 2>/dev/null || true; }
upstream_mode() { git -C "$up" ls-tree "$1" -- "$2" | awk '{print $1}'; }

# Blob id of the local file (symlink target for links), or empty when absent.
local_blob() {
  local path="$target/$1"
  if [[ -L "$path" ]]; then
    printf '%s' "$(readlink "$path")" | git hash-object --stdin
  elif [[ -f "$path" ]]; then
    git hash-object --no-filters -- "$path"
  fi
}

list_paths() { # release, path list...
  local ref="$1"; shift
  git -C "$up" ls-tree -r --name-only "$ref" -- "$@"
}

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
    fail "no $VERSION_FILE; run with --detect and pass --from, or onboard through bootstrap"
  from="$(jq -r '.release' "$target/$VERSION_FILE")"
  recorded_commit="$(jq -r '.commit' "$target/$VERSION_FILE")"
  [[ "$(tag_commit "$from")" == "$recorded_commit" ]] ||
    fail "release $from no longer points to recorded commit $recorded_commit; releases must be immutable"
fi
[[ -n "$to" ]] || to="$(release_tags | tail -1)"
tag_commit "$from" >/dev/null || fail "unknown release: $from"
to_commit="$(tag_commit "$to")" || fail "unknown release: $to"
[[ "$from" != "$to" ]] || { printf 'Already at %s; nothing to sync.\n' "$to"; exit 0; }

updates=(); deletes=(); conflicts=(); current=()
while IFS= read -r p; do
  base="$(upstream_blob "$from" "$p")"
  new="$(upstream_blob "$to" "$p")"
  mine="$(local_blob "$p")"
  if [[ "$mine" == "$new" ]]; then
    current+=("$p")
  elif [[ "$mine" == "$base" ]] || in_list "$p" "${take_upstream[@]+"${take_upstream[@]}"}"; then
    if [[ -z "$new" ]]; then deletes+=("$p"); else updates+=("$p"); fi
  elif in_list "$p" "${keep_local[@]+"${keep_local[@]}"}"; then
    current+=("$p")
  else
    conflicts+=("$p")
  fi
done < <({ list_paths "$from" "${UPSTREAM_PATHS[@]}"; list_paths "$to" "${UPSTREAM_PATHS[@]}"; } | sort -u)

migrations=()
while IFS= read -r p; do [[ -n "$p" ]] && migrations+=("$p"); done \
  < <(git -C "$up" diff --name-only "$from" "$to" -- "${FORK_PATHS[@]}")
notes=()
while IFS= read -r p; do [[ -n "$p" ]] && notes+=("$p"); done \
  < <(git -C "$up" diff --name-only --diff-filter=A "$from" "$to" -- docs/migrations/)

section() { # title, items...
  local title="$1"; shift
  printf '\n%s (%s)\n' "$title" "$#"
  local item
  for item in "$@"; do printf '  %s\n' "$item"; done
}

printf 'Boilerplate sync %s -> %s (%s)\n' "$from" "$to" "${to_commit:0:12}"
section "Update" "${updates[@]+"${updates[@]}"}"
section "Delete" "${deletes[@]+"${deletes[@]}"}"
section "Conflict: changed locally, not written" "${conflicts[@]+"${conflicts[@]}"}"
section "Customer-owned files changed upstream: migrate by hand" "${migrations[@]+"${migrations[@]}"}"
section "Migration notes in this range" "${notes[@]+"${notes[@]}"}"
if [[ ${#conflicts[@]} -gt 0 ]]; then
  if $show_diff; then
    for p in "${conflicts[@]}"; do
      printf '\n--- %s: release %s (-) versus local (+)\n' "$p" "$to"
      diff -u <(git -C "$up" show "$to:$p" 2>/dev/null || true) \
        <(if [[ -L "$target/$p" ]]; then readlink "$target/$p"; else cat "$target/$p" 2>/dev/null || true; fi) || true
    done
  else
    printf '\nRe-run with --diff to see each conflict.\n'
  fi
  printf 'Resolve each with --keep-local PATH or --take-upstream PATH.\n'
fi

$apply || { printf '\nReport only. Re-run with --apply to write updates.\n'; exit 0; }
[[ ${#conflicts[@]} -eq 0 ]] || fail "unresolved conflicts; nothing written" 2

for p in "${updates[@]+"${updates[@]}"}"; do
  dest="$target/$p"
  mkdir -p "$(dirname "$dest")"
  mode="$(upstream_mode "$to" "$p")"
  rm -f -- "$dest"
  if [[ "$mode" == "120000" ]]; then
    ln -s "$(git -C "$up" show "$to:$p")" "$dest"
  else
    git -C "$up" show "$to:$p" > "$dest"
    [[ "$mode" == "100755" ]] && chmod +x "$dest"
  fi
done
for p in "${deletes[@]+"${deletes[@]}"}"; do rm -f -- "$target/$p"; done

kept_json="$(printf '%s\n' "${keep_local[@]+"${keep_local[@]}"}" | jq -R . | jq -s 'map(select(length > 0))')"
jq -n --arg upstream "$upstream" --arg release "$to" --arg commit "$to_commit" \
  --arg from "$from" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson kept "$kept_json" \
  '{upstream: $upstream, release: $release, commit: $commit, previous_release: $from, synced_at: $at, kept_local: $kept}' \
  > "$target/$VERSION_FILE"
printf '\nWrote %s updates, %s deletions; recorded %s in %s.\n' "${#updates[@]}" "${#deletes[@]}" "$to" "$VERSION_FILE"
