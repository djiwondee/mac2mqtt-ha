#!/usr/bin/env bash
# Decides which of the two release draft runs builds, the Intel or the Apple silicon one.
# Both are requested at the same time; the one that got its runner first builds, the other ends.
# Prints won=true or won=false. Needs GH_TOKEN, GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_SHA,
# VERSION, OTHER_WORKFLOW (file name) and WINS_TIES (true for exactly one of the two).
set -euo pipefail

done_or_lost() { echo "won=false"; echo "$1" >&2; exit 0; }

# The draft for this commit is complete: nothing left to do.
draft="$(gh release view "$VERSION" --repo "$GITHUB_REPOSITORY" --json isDraft,targetCommitish,assets \
  --jq '[.isDraft, .targetCommitish, (.assets | length)] | @tsv' 2>/dev/null || true)"
if [[ "$draft" == "true"$'\t'"$GITHUB_SHA"$'\t'2 ]]; then done_or_lost "The draft for this commit exists already."; fi

# started_at only counts once a job is in progress: queued jobs carry the time they were queued.
started() {
  gh api "repos/$GITHUB_REPOSITORY/actions/runs/$1/jobs" \
    --jq '[.jobs[] | select((.name | endswith("draft")) and .status == "in_progress") | .started_at][0] // ""'
}

sleep "${SETTLE_SECONDS:-10}"   # two runners assigned at the same moment have to see each other
# All runs in progress: a newer one that only checks the tests must not hide the one that builds.
other_runs="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/$OTHER_WORKFLOW/runs?head_sha=$GITHUB_SHA&status=in_progress&per_page=50" \
  --jq '.workflow_runs[].id')"
other=""
for run in $other_runs; do
  other="$(started "$run")"
  if [[ -n "$other" ]]; then break; fi
done
mine="$(started "$GITHUB_RUN_ID")"

if [[ -n "$other" ]]; then
  if [[ -z "$mine" || "$other" < "$mine" || ( "$other" == "$mine" && "$WINS_TIES" != true ) ]]; then
    done_or_lost "The other runner started first and builds the draft."
  fi
fi
echo "won=true"
echo "This runner builds the draft." >&2
