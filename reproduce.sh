#!/usr/bin/env bash
# Reproduces two GitHub Actions / pull request defects:
#   1. A pull_request workflow that fails at startup is not shown on the PR, so the PR looks green.
#   2. After the cause is fixed, the failed run cannot be re-run.
#
# Usage: ./reproduce.sh <owner>/<new-public-repo-name>
# Requires: gh (authenticated with repo scope), git, jq.
set -euo pipefail

repo="${1:?usage: $0 <owner>/<new-public-repo-name>}"
src_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

log() { printf '\n== %s\n' "$*"; }

wait_for_completed_run() {
  local workflow_path="$1" head_sha="$2" deadline=$((SECONDS + 600)) run
  while ((SECONDS < deadline)); do
    run="$(gh api "repos/$repo/actions/runs?event=pull_request&head_sha=$head_sha&per_page=50" \
      --jq "[.workflow_runs[] | select(.path == \"$workflow_path\")][0] // empty")"
    if [[ -n "$run" && "$(jq -r .status <<<"$run")" == "completed" ]]; then
      printf '%s\n' "$run"
      return 0
    fi
    sleep 10
  done
  echo "Timed out waiting for $workflow_path on $head_sha" >&2
  return 1
}

log "Creating public repository $repo"
cp -R "$src_dir/.github" "$src_dir/README.md" "$src_dir/reproduce.sh" "$work_dir/"
sed -i.bak -E "s#uses: [^/]+/[^/]+/(\.github/workflows/reusable\.yml@)#uses: $repo/\1#" \
  "$work_dir/.github/workflows/pr_check.yml"
rm "$work_dir/.github/workflows/pr_check.yml.bak"
git -C "$work_dir" init -q -b main
git -C "$work_dir" add -A
git -C "$work_dir" commit -q -m "Add startup failure repro"
gh repo create "$repo" --public \
  --description "Repro: startup-failed pull_request workflow is hidden from PR checks and cannot be re-run" \
  --source "$work_dir" --remote origin --push

log "Opening a pull request (branch reusable-ref does not exist yet)"
git -C "$work_dir" switch -q -c feature
printf 'Trivial change for the repro PR.\n' >"$work_dir/CHANGE.txt"
git -C "$work_dir" add CHANGE.txt
git -C "$work_dir" commit -q -m "Trivial PR change"
git -C "$work_dir" push -q origin feature
head_sha="$(git -C "$work_dir" rev-parse HEAD)"
pr_url="$(gh pr create --repo "$repo" --base main --head feature \
  --title "Repro: startup failure is hidden from PR checks" \
  --body "pr_check.yml fails at startup because its reusable workflow ref does not exist. The PR still looks green.")"
pr_number="${pr_url##*/}"
echo "$pr_url"

log "Waiting for both pull_request workflow runs to complete"
pr_check_run="$(wait_for_completed_run .github/workflows/pr_check.yml "$head_sha")"
wait_for_completed_run .github/workflows/healthy.yml "$head_sha" >/dev/null
run_id="$(jq -r .id <<<"$pr_check_run")"
suite_id="$(jq -r .check_suite_id <<<"$pr_check_run")"

log "pr_check workflow run (failed at startup)"
jq '{id, name, path, event, status, conclusion, run_attempt, head_sha, html_url}' <<<"$pr_check_run"
gh api "repos/$repo/actions/runs/$run_id/jobs" --jq '{jobs_total_count: .total_count}'

log "pr_check check suite: failed and linked to the PR, but contains no check runs"
gh api "repos/$repo/check-suites/$suite_id" \
  --jq '{id, status, conclusion, latest_check_runs_count, pull_requests: [.pull_requests[].number]}'

log "What the PR reports (no required checks configured)"
for _ in 1 2 3 4 5 6; do
  merge_state="$(gh pr view "$pr_number" --repo "$repo" --json mergeStateStatus --jq .mergeStateStatus)"
  [[ "$merge_state" != "UNKNOWN" ]] && break
  sleep 5
done
gh pr view "$pr_number" --repo "$repo" --json mergeStateStatus,statusCheckRollup \
  --jq '{mergeStateStatus, checks: [.statusCheckRollup[] | {name, workflowName, conclusion}]}'
gh pr checks "$pr_number" --repo "$repo" || true

log "Fixing the cause: creating branch reusable-ref"
main_sha="$(gh api "repos/$repo/git/ref/heads/main" --jq .object.sha)"
gh api "repos/$repo/git/refs" -f ref=refs/heads/reusable-ref -f sha="$main_sha" --jq '{ref, sha: .object.sha}'

log "Attempting to re-run the failed pr_check run after the fix"
gh api -X POST "repos/$repo/actions/runs/$run_id/rerun" || true
gh api -X POST "repos/$repo/actions/runs/$run_id/rerun-failed-jobs" || true

log "Done"
echo "PR:          $pr_url"
echo "Failed run:  $(jq -r .html_url <<<"$pr_check_run")"
