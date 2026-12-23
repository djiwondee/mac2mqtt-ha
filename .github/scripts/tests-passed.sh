#!/usr/bin/env bash
# Prints passed=true if the Tests workflow has passed on main for the commit GITHUB_SHA, else passed=false.
# Fails instead if a person started the run by hand, so they see why there is no draft.
# Needs GH_TOKEN, GITHUB_REPOSITORY, GITHUB_SHA and GITHUB_EVENT_NAME.
#
# The job "Result" of tests.yml decides, not the conclusion of the whole run: GitHub calls a run failed
# as soon as one platform got no runner, although the tests passed on the other one.
set -euo pipefail

# Only runs for main of this repository. The one started last comes first; that is also a re-run.
runs="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/tests.yml/runs?head_sha=$GITHUB_SHA&branch=main&status=completed&per_page=50" \
  --jq "[.workflow_runs[] | select((.event == \"push\" or .event == \"workflow_dispatch\")
         and .head_repository.full_name == \"$GITHUB_REPOSITORY\" and .head_branch == \"main\" and .head_sha == \"$GITHUB_SHA\")]
        | sort_by(.run_started_at) | reverse | .[].id")"

result=""
for run in $runs; do
  result="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run/jobs?filter=latest&per_page=100" \
    --jq '[.jobs[] | select(.name == "Result") | .conclusion][0] // ""')"
  # A run that was cancelled, for example by a newer one, says nothing: look at the one before.
  if [[ "$result" == success || "$result" == failure ]]; then break; fi
done

if [[ "$result" == success ]]; then
  echo "passed=true"
  echo "The tests passed for $GITHUB_SHA (run $run)." >&2
  exit 0
fi
echo "passed=false"
if [[ "$GITHUB_EVENT_NAME" == workflow_dispatch ]]; then
  echo "::error::The Tests workflow has not passed for $GITHUB_SHA. Run it first; the draft then starts by itself." >&2
  exit 1
fi
# The tests failed or ran nowhere, or main has moved on: the newer commit gets its own run.
echo "The tests have not passed for $GITHUB_SHA, no draft." >&2
