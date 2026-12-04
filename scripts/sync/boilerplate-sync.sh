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
# CI pipelines: a local version that differs from the release is never merged
# automatically; the user decides (keep, take the release, or combine by hand).
DECISION_FILES=(bitbucket-pipelines.yml .gitlab-ci.yml .github/workflows/template-contract.yml)
# Files the repository must have before the template tests can pass.
CONTRACT_FILES=(WORKSPACE.md config/customer-context.yaml config/standards-binding.yaml config/infrastructure-source-index.json)

usage() {
  cat <<'USAGE'
Usage: boilerplate-sync.sh [options]
  --target DIR          customer repository (default: .)
  --upstream URL|PATH   boilerplate repository (default: dasmeta/boilerplate-infrastructure, or $BOILERPLATE_UPSTREAM)
  --from TAG            release the repository was last synced from (default: from .boilerplate-sync.json)
  --to TAG              release to sync to (report default: latest release tag; required with --apply)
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

$apply && [[ -z "$to" ]] && fail "--apply needs --to <release>: pin the release you previewed"
command -v git >/dev/null || fail "git is required"
command -v jq >/dev/null || fail "jq is required"
target="$(CDPATH='' cd -- "$target" && pwd)"
# The version record is read and replaced by the sync; a symlink there could
# redirect that write to a customer-owned file.
if [[ -L "$target/$VERSION_FILE" ]] || { [[ -e "$target/$VERSION_FILE" ]] && [[ ! -f "$target/$VERSION_FILE" ]]; }; then
  fail "$VERSION_FILE must be a regular file, not a symlink or folder; replace it with a regular file and re-run"
fi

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

# Prints the first folder on the way to a path that is a symlink in the
# customer repository. Writing through it could land outside the
# boilerplate-owned area (for example in config/), so such paths are never
# written.
linked_parent() {
  local rest="$1" prefix=""
  while [[ "$rest" == */* ]]; do
    prefix="${prefix:+$prefix/}${rest%%/*}"
    rest="${rest#*/}"
    if [[ -L "$target/$prefix" ]]; then printf '%s' "$prefix"; return 0; fi
  done
  return 1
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
  if (( best_score == 0 )); then
    printf 'Inconclusive: no boilerplate-owned file matches any release.\n'
    printf 'Ask the user which release the repository started from and pass it as --from.\n'
    exit 3
  fi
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

# Files that still needed a decision when the release was recorded. A later
# run to the same release resumes them instead of reporting "Already at".
pending=(); pending_from=""; resume=false
if [[ -f "$target/$VERSION_FILE" ]]; then
  while IFS= read -r p; do [[ -n "$p" ]] && pending+=("$p"); done \
    < <(jq -r '.pending_decisions // [] | .[]' "$target/$VERSION_FILE")
  pending_from="$(jq -r '.pending_from // empty' "$target/$VERSION_FILE")"
fi
base_release="$from"
if [[ "$from" == "$to" ]]; then
  if [[ ${#pending[@]} -eq 0 ]]; then
    printf 'Already at %s; nothing to sync.\n' "$to"; exit 0
  fi
  resume=true
  base_release="${pending_from:-$from}"
  tag_commit "$base_release" >/dev/null || fail "unknown pending release: $base_release"
  printf 'Resuming %s file(s) that still need a decision for %s.\n' "${#pending[@]}" "$to"
fi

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
  if git merge-file -p -L local -L "release $base_release" -L "release $to" "$m" "$b" "$n" > "$out" 2>/dev/null; then
    echo merged
  elif in_list "$(basename "$p")" "${UNION_MERGE_FILES[@]}"; then
    # Keep both sides, dropping repeated entries (comments and blank lines stay).
    git merge-file -p --union "$m" "$b" "$n" | awk '!(NF && $0 !~ /^#/ && seen[$0]++)' > "$out"
    echo union
  else
    git merge-file -p -L local -L "release $base_release" -L "release $to" "$m" "$b" "$n" > "$out" 2>/dev/null || true
    echo markers
  fi
}

candidate_paths() {
  if $resume; then printf '%s\n' "${pending[@]}"; return; fi
  { list_paths "$base_release" "${UPSTREAM_PATHS[@]}"; list_paths "$to" "${UPSTREAM_PATHS[@]}"; } | sort -u
}

updates=(); deletes=(); auto_merged=(); markers=(); manual=(); kept=(); current=()
linked=(); ci_decisions=()
while IFS= read -r p; do
  base="$(upstream_blob "$base_release" "$p")"
  new="$(upstream_blob "$to" "$p")"
  mine="$(local_blob "$p")"
  if link="$(linked_parent "$p")"; then
    # Never follow a folder symlink: it can point at customer-owned files.
    [[ "$mine" == "$new" ]] || { manual+=("$p"); linked+=("$p -> $link"); }
  elif [[ "$mine" == "$new" ]]; then
    current+=("$p")
  elif in_list "$p" "${take_upstream[@]+"${take_upstream[@]}"}"; then
    if [[ -z "$new" ]]; then deletes+=("$p"); else updates+=("$p"); fi
  elif in_list "$p" "${keep_local[@]+"${keep_local[@]}"}"; then
    kept+=("$p")
  elif [[ "$mine" == "$base" ]]; then
    if [[ -z "$new" ]]; then deletes+=("$p"); else updates+=("$p"); fi
  elif [[ -z "$new" ]]; then
    kept+=("$p")  # removed upstream but changed locally: keep and report
  elif in_list "$p" "${DECISION_FILES[@]}"; then
    manual+=("$p"); ci_decisions+=("$p")  # local CI pipeline differs: user decides
  else
    case "$(try_merge "$p" "$base")" in
      merged|union) auto_merged+=("$p") ;;
      markers) markers+=("$p") ;;
      *) manual+=("$p") ;;
    esac
  fi
done < <(candidate_paths)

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
for entry in "${linked[@]+"${linked[@]}"}"; do
  follow_ups+=("before merge: ${entry%% -> *} is under the symlinked folder ${entry#* -> }; the sync never writes through a symlink. Replace the link with a real folder or keep it, then re-run")
done
for p in "${ci_decisions[@]+"${ci_decisions[@]}"}"; do
  follow_ups+=("before merge: the local CI pipeline $p differs from release $to; keep it (--keep-local $p), take the release (--take-upstream $p), or combine them by hand, then re-run")
done
for p in "${manual[@]+"${manual[@]}"}"; do
  in_list "$p" "${ci_decisions[@]+"${ci_decisions[@]}"}" && continue
  printf '%s\n' "${linked[@]+"${linked[@]}"}" | grep -Fq "$p -> " && continue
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
# On a resumed run, keep what the earlier run recorded and replace only the
# entries for the files decided now.
previous='{}'
$resume && previous="$(cat "$target/$VERSION_FILE")"
# Write to a temporary file next to the record, then rename it into place:
# the rename replaces the directory entry and never follows a symlink.
state_tmp="$(mktemp "$target/$VERSION_FILE.XXXXXX")"
jq -n --arg upstream "$upstream" --arg release "$to" --arg commit "$to_commit" \
  --arg from "$from" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --arg base "$base_release" \
  --argjson prev "$previous" \
  --argjson redo "$(json_array "${pending[@]+"${pending[@]}"}")" \
  --argjson kept "$(json_array "${kept[@]+"${kept[@]}"}")" \
  --argjson merged "$(json_array "${auto_merged[@]+"${auto_merged[@]}"}")" \
  --argjson follow "$(json_array "${follow_ups[@]+"${follow_ups[@]}"}")" \
  --argjson pending "$(json_array "${manual[@]+"${manual[@]}"}")" \
  'def uniq: reduce .[] as $x ([]; if index([$x]) then . else . + [$x] end);
   def about($paths): . as $f | any($paths[]; . as $p | $f | contains(" " + $p + " "));
   {upstream: $upstream, release: $release, commit: $commit,
    previous_release: ($prev.previous_release // $from), synced_at: $at,
    kept_local: ((($prev.kept_local // []) - $redo) + $kept | uniq),
    auto_merged: ((($prev.auto_merged // []) - $redo) + $merged | uniq),
    follow_ups: ([($prev.follow_ups // [])[] | select(about($redo) | not)] + $follow | uniq),
    pending_decisions: $pending}
   + (if ($pending | length) > 0 then {pending_from: $base} else {} end)' \
  > "$state_tmp" || { rm -f -- "$state_tmp"; fail "could not write $VERSION_FILE"; }
chmod 644 "$state_tmp"
if [[ -L "$target/$VERSION_FILE" || -d "$target/$VERSION_FILE" ]]; then
  rm -f -- "$state_tmp"; fail "$VERSION_FILE became a symlink or folder during the sync; not written"
fi
mv -f -- "$state_tmp" "$target/$VERSION_FILE"
printf '\nApplied: %s updates, %s deletions, %s auto-merged, %s with conflict markers. Recorded %s in %s.\n' \
  "${#updates[@]}" "${#deletes[@]}" "${#auto_merged[@]}" "${#markers[@]}" "$to" "$VERSION_FILE"
if [[ ${#manual[@]} -gt 0 ]]; then
  printf '%s file(s) still need a decision. Re-run with --to %s and --keep-local or --take-upstream for each; the release stays open until they are decided.\n' \
    "${#manual[@]}" "$to"
fi
if [[ ${#follow_ups[@]} -gt 0 ]]; then
  printf 'Tell the user every FOLLOW-UP ACTION above and list them in the PR.\n'
fi
