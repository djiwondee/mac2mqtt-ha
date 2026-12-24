#!/usr/bin/env bash
# Starts a failed Tests run again if it got no runner, at most MAX_ATTEMPTS attempts in total.
# Needs GH_TOKEN, GITHUB_REPOSITORY, RUN_ID, RUN_ATTEMPT, RUN_SHA and MAX_ATTEMPTS.
set -euo pipefail

# A job that never got a runner has no steps.
started="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$RUN_ID/attempts/$RUN_ATTEMPT/jobs" \
  --jq '[.jobs[] | select((.steps | length) > 0)] | length')"
if [[ "$started" != 0 ]]; then echo "The tests ran and failed, no retry."; exit 0; fi

if (( RUN_ATTEMPT >= MAX_ATTEMPTS )); then
  echo "::warning::No Mac runner in $RUN_ATTEMPT attempts, giving up. Re-run the Tests workflow by hand."
  exit 0
fi

# An old run started again would cancel the tests of the newer commit (concurrency in tests.yml).
head="$(gh api "repos/$GITHUB_REPOSITORY/commits/main" --jq .sha)"
if [[ "$head" != "$RUN_SHA" ]]; then echo "main has moved on, no retry."; exit 0; fi

gh run rerun "$RUN_ID" --repo "$GITHUB_REPOSITORY"
echo "No runner in attempt $RUN_ATTEMPT, started again."
