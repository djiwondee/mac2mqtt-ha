#!/usr/bin/env bash
# Prints passed=true if the Tests workflow has passed on main for the commit GITHUB_SHA, else passed=false.
# Fails instead if a person started the run by hand, so they see why there is no draft.
# Needs GH_TOKEN, GITHUB_REPOSITORY, GITHUB_SHA and GITHUB_EVENT_NAME.
set -euo pipefail

# Pull request runs test a merge commit that is not on main, so they do not count.
count="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/tests.yml/runs?head_sha=$GITHUB_SHA&branch=main&status=success" \
  --jq '[.workflow_runs[] | select(.event != "pull_request")] | length')"

if [[ "$count" -gt 0 ]]; then
  echo "passed=true"
  echo "The tests passed for $GITHUB_SHA." >&2
  exit 0
fi
echo "passed=false"
if [[ "$GITHUB_EVENT_NAME" == workflow_dispatch ]]; then
  echo "::error::The Tests workflow has not passed for $GITHUB_SHA. Run it first; the draft then starts by itself." >&2
  exit 1
fi
# main has moved on since the tests that started this run: the newer commit gets its own run.
echo "The tests have not passed for $GITHUB_SHA, no draft." >&2
