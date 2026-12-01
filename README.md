# Startup-failed PR workflow is hidden from PR checks and cannot be re-run

Minimal reproduction for two related GitHub Actions / pull request defects.

## Summary

1. **A failed check is invisible on the pull request.** When a `pull_request`
   workflow fails during startup (for example, a called reusable workflow
   references a branch that does not exist), GitHub records a failed workflow
   run and a failed check suite linked to the PR, but creates **no check runs**.
   The PR lists only the other workflows ("1 / 1 checks OK") and is mergeable
   (`mergeStateStatus: CLEAN`). Reviewers have no signal that a validation
   workflow never ran. Only a branch ruleset that requires the missing check by
   name stops the merge (`BLOCKED`), and even then the PR's checks list still
   shows no failure.
2. **The failure cannot be re-run after the cause is fixed.** After the missing
   ref is restored, re-running the failed run returns
   `HTTP 403: This workflow run cannot be retried` for both `rerun` and
   `rerun-failed-jobs`. The only ways to get a new run are to push a new commit
   or to close and reopen the PR, which re-triggers every `pull_request`
   workflow and notifies watchers. Related:
   [community discussion #184214](https://github.com/orgs/community/discussions/184214).

## Live example

- [PR #1](https://github.com/willrichboa/gha-startup-failure-pr-checks-repro/pull/1)
  (no required checks): shows "1 / 1 checks OK" and is `CLEAN`, while
  [run 46692860050](https://github.com/willrichboa/gha-startup-failure-pr-checks-repro/actions/runs/46692860050)
  for the same commit failed with
  `Invalid workflow file: .github/workflows/pr_check.yml#L13`. Branch
  `reusable-ref` was then created; that run still cannot be re-run.
- [PR #2](https://github.com/willrichboa/gha-startup-failure-pr-checks-repro/pull/2)
  (base `ruleset-base` requires `call_reusable / reusable_job`): `BLOCKED`, but
  the checks list still shows only `healthy` passing and `gh pr checks` exits 0.
  Its `pr_check.yml` calls the still-missing ref `reusable-ref-2`
  ([run 46693383367](https://github.com/willrichboa/gha-startup-failure-pr-checks-repro/actions/runs/46693383367)).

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

1. Push this repository's `main` branch to a new repository and change the
   `owner/repo` prefix on the `uses:` line in `pr_check.yml` to that
   repository. Do **not** create branch `reusable-ref`.
2. Open a PR from any branch with a trivial change.
3. Open the **Actions** tab: `pr_check` has a failed run with zero jobs.
4. Open the PR: only `healthy` is listed ("1 / 1 checks OK"), and the PR is
   mergeable.
5. Create branch `reusable-ref` from `main`.
6. Try to re-run the failed `pr_check` run with `gh run rerun <run-id>` or the
   REST API.

## Expected

- A workflow run that fails during startup for a PR appears on that PR as a
  failed check (or at least as a failed workflow entry), so the PR does not
  look fully green.
- After the cause is fixed, the failed run can be re-run without a new commit
  or a PR close/reopen.

## Actual

- The run concludes `failure` with `jobs.total_count = 0` and this annotation:

  ```text
  error parsing called workflow ".github/workflows/pr_check.yml" -> "willrichboa/gha-startup-failure-pr-checks-repro/.github/workflows/reusable.yml@reusable-ref" : failed to fetch workflow: reference to workflow should be either a valid branch, tag, or commit
  ```

- Its check suite is linked to the PR but has no check runs:

  ```json
  {"conclusion":"failure","id":126285576389,"latest_check_runs_count":0,"pull_requests":[1],"status":"completed"}
  ```

- The PR's `statusCheckRollup`, `gh pr checks`, and the PR checks UI omit it:

  ```json
  {"checks":[{"conclusion":"SUCCESS","name":"healthy","workflowName":"healthy"}],"mergeStateStatus":"CLEAN"}
  ```

- Both re-run endpoints are rejected after the ref exists:

  ```json
  {"message":"This workflow run cannot be retried","documentation_url":"https://docs.github.com/rest/actions/workflow-runs#re-run-a-workflow","status":"403"}
  {"message":"This workflow run cannot be retried","documentation_url":"https://docs.github.com/rest/actions/workflow-runs#re-run-failed-jobs-from-a-workflow-run","status":"403"}
  ```
