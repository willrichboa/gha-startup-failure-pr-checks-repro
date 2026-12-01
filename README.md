# Startup-failed PR workflow is hidden from PR checks and cannot be re-run

Minimal reproduction for two related GitHub Actions / pull request defects.

## Summary

1. **A failed check is invisible on the pull request.** When a `pull_request`
   workflow fails during startup (for example, a called reusable workflow
   references a branch that does not exist), GitHub records a failed workflow
   run and a failed check suite linked to the PR, but creates **no check runs**.
   The PR checks list shows only the other workflows, and the merge box reports
   that all checks passed. Reviewers have no signal that a validation workflow
   never ran. Only a branch ruleset that requires a specific check name keeps
   the PR blocked, and then it shows only "Expected — Waiting for status to be
   reported" rather than a failure.
2. **The failure cannot be re-run after the cause is fixed.** After the missing
   ref is restored, re-running the failed run returns
   `HTTP 403: This workflow run cannot be retried` for both `rerun` and
   `rerun-failed-jobs`. The only ways to get a new run are to push a new commit
   or to close and reopen the PR, which re-triggers every `pull_request`
   workflow and notifies watchers.

## Files

| File | Purpose |
| --- | --- |
| `.github/workflows/healthy.yml` | Passing `pull_request` check. |
| `.github/workflows/reusable.yml` | Trivial reusable workflow. |
| `.github/workflows/pr_check.yml` | `pull_request` workflow that calls `reusable.yml@reusable-ref`; that branch does not exist when the PR is opened. |
| `reproduce.sh` | Creates a fresh public repository, opens the PR, prints the evidence, restores the ref, and attempts the re-run. |

## Reproduce

```bash
./reproduce.sh <your-user>/<new-public-repo-name>
```

Requires an authenticated `gh` CLI, `git`, and `jq`.

Manual steps:

1. Push this repository's `main` branch to a new repository and edit the
   `uses:` line in `pr_check.yml` so `OWNER/REPO` is that repository.
   Do **not** create branch `reusable-ref`.
2. Open a PR from any branch with a trivial change.
3. Open the **Actions** tab: `pr_check` has a failed run with zero jobs.
4. Open the PR: only `healthy` is listed, and the merge box reports that all
   checks passed.
5. Create branch `reusable-ref` from `main`.
6. Try to re-run the failed `pr_check` run from the UI or API.

## Expected

- A workflow run that fails during startup for a PR appears on that PR as a
  failed check (or at least as a failed workflow entry) and prevents an
  all-green merge box.
- After the cause is fixed, the failed run can be re-run without a new commit
  or a PR close/reopen.

## Actual

- The run concludes `failure` with `jobs.total_count = 0`. Its check suite is
  `completed/failure`, linked to the PR, with `latest_check_runs_count = 0`.
- The PR's `statusCheckRollup`, `gh pr checks`, and the PR checks UI omit it.
  Without required checks, the PR is mergeable and looks green.
- `POST /repos/{owner}/{repo}/actions/runs/{run_id}/rerun` returns
  `403 This workflow run cannot be retried`.
