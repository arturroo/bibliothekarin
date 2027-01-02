# Code Review Verification (Iteration 2): Story 1.1.2 — Terraform `~> 7.0` Bootstrap, GCS Remote State & GitHub Actions WIF

**Reviewer:** Joi (Principal Google Fullstack, Data Engineering & ML Systems Perspective)  
**Branch:** `feat/s1-1-2-terraform-wif`  
**Target Branch:** `origin/main`  
**Date:** 2027-01-02  
**Iteration:** 2 (Verification Pass against Iteration 1 Fullstack & Security Findings)  
**Status:** **Approved (`0 P0 | 0 P1 | 0 P2 | 1 P3`) — Ready to Execute Bootstrap & Merge**

---

## 1. Summary Verdict

```
+-------------------------------------------------------------------------------+
| ITERATION 2 SEVERITY BREAKDOWN                                                |
|  - P0 (Critical Blockers):                                        0 findings  |
|  - P1 (High Priority / Logic, Idempotency, Security):             0 findings  |
|  - P2 (Medium Priority / Cross-Doc Parity, Validation):           0 findings  |
|  - P3 (Low / Non-Blocking Polish):                                1 finding   |
+-------------------------------------------------------------------------------+
```

All Iteration 1 findings (`FS-01`..`FS-04` + P3 polish items) and all security remediation edits (`SEC-01`..`SEC-07`) are verified closed with **zero new PowerShell 5.1, YAML, bash, or HCL regressions**.

---

## 2. Iteration 1 & Security Remediation Verification Matrix

| Item | Severity | Verification Result | Observed Evidence |
| :--- | :--- | :--- | :--- |
| **FS-01** | P1 | **Closed** | [`Invoke-External`](../scripts/bootstrap_wif.ps1#L68-L116) temporarily sets `$ErrorActionPreference = "Continue"`, splits `[System.Management.Automation.ErrorRecord]` into `StdErr` and standard output into `StdOut`, and preserves combined `Output` for error/not-found matching. Machine-parsed callers (`projNumCheck`, `poolStateCheck`, `provStateCheck`, `envGet`, `policiesResp`) read `.StdOut`. `poolStateCheck` explicitly branches on `DELETED`, `ACTIVE`, and throws on unexpected states; `provStateCheck` handles `DELETED`, `-ne "ACTIVE"`, and updates. Verified in Windows PowerShell 5.1 (`StdOut -eq "ACTIVE"` even when `stderr` emits warnings). |
| **FS-02** | P2 | **Closed** | [`docs/ADR-000-system-architecture.md`](../../../docs/ADR-000-system-architecture.md#L127) now reads `"project-local WIF pool/provider + dedicated project-local versioned GCS state bucket (Firebase deferred to Epic 6)"`. |
| **FS-03** | P2 | **Closed** | [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L214-L226) queries `gcloud projects describe $ProjectId --format=value(projectNumber)` and throws an actionable mismatch error if `$projNumCheck.StdOut -ne $ProjectNumber`. |
| **FS-04** | P2 | **Closed** | [`GEMINI.md`](../../../GEMINI.md#L39) no longer marks `terraform/` as `*(Planned)*`; file size is `7,849` bytes (under the `16 KB` budget). |
| **P3 Fixes** | P3 | **Closed** | (1) [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L87) & [L178](../../../.github/workflows/terraform.yml#L178) pass `GCP_PROJECT_ID` as the displayed secret name; (2) [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L283) interpolates `$GitHubRepo` in `--description`; (3) [`BACKLOG.md`](../../../BACKLOG.md#L26) names dual RO/RW SAs (`sa-gha-tf-plan` / `sa-gha-tf-apply`); (4) [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L242-L252) defines `esc` for `|` and backticks across keys, arrays, objects, and scalars. |
| **SEC-01..07** | P1–P3 | **Verified Clean** | (1) **SEC-01:** [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L390-L398) removes unconditional `projectIamAdmin` and `serviceAccountAdmin` (grants `roles/viewer` + `roles/serviceusage.serviceUsageAdmin` only); (2) **SEC-02:** all `uses:` pins in [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L32-L198) use verified 40-char commit SHAs (`actions/checkout`, `hashicorp/setup-terraform`, `google-github-actions/auth`); (3) **SEC-03:** `attribute.job_workflow_ref` mapped and enforced via `assertion.job_workflow_ref.startsWith('$GitHubRepo/.github/workflows/terraform.yml@')`; (4) **SEC-04:** strict `[ValidatePattern(...)]` on all parameters and hardcoded `$GitHubOidcIssuer`; (5) **SEC-05:** `persist-credentials: false` on all 3 checkout steps; (6) **SEC-06:** `Set-GitHubSecretFromStdin` streams UTF-8 no-BOM bytes via `ProcessStartInfo` stdin (tested in PS 5.1), `Invoke-External` error fallback avoids printing raw argv, and `GET` preserves existing `gcp-apply` environment rules; (7) **SEC-07:** [`variables.tf`](../../../terraform/variables.tf#L27) uses `^[a-z0-9-]+\\.googleapis\\.com$` and `attribute.repo_ref_env` guards both `'ref' in assertion` and `'environment' in assertion`. |

---

## 3. Remaining Non-Blocking Polish Note (P3)

1. **[P3 — Markdown Pipe Escaping in `jq`]** In [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L243), `gsub("\\|"; "\\\\|")` emits `\\|` (two backslashes before `|`) instead of `\|` (`"\\|"` in `jq` string literal), because `jq` replacement strings do not unescape `\\` a second time. Non-blocking because Story 1.1.2 outputs (`default_region`, `enabled_apis`, `enabled_apis_count`) contain no pipe characters; optionally tighten to `gsub("\\|"; "\\|")` in a future touch.

---

## 4. Verification Checks Executed (Iteration 2)

- [x] **PowerShell 5.1 AST Check:** `bootstrap_wif.ps1` parsed with `PS_AST_ERRORS: 0`
- [x] **PowerShell 5.1 Runtime Behavior Checks:** Verified `Invoke-External` `StdOut`/`StdErr` separation (`STDOUT=[ACTIVE]`, `STDERR=[WARNING: update available]`, `EQUAL_ACTIVE=True`) and `Set-GitHubSecretFromStdin` `ProcessStartInfo` UTF-8 stdin piping (`EXIT=0`)
- [x] **Terraform Formatting & Validation (WSL):** `terraform -chdir=terraform fmt -check -recursive -diff` and `terraform -chdir=terraform validate -no-color` passed (`Success! The configuration is valid.`)
- [x] **YAML & Bash Syntax Checks:** `PyYAML` parsed `.github/workflows/terraform.yml` (`static-checks`, `terraform-plan`, `terraform-apply`); `wsl bash -n` passed (`rc=0`) across all 10 `run:` steps; `gh api` verified all 3 pinned 40-char action commit SHAs exist upstream
- [x] **Gitignore, Links & Size Checks:** `git check-ignore -v` confirmed `.gitignore` negations; `0` broken relative markdown links across modified/new docs; `GEMINI.md` = `7,849` bytes (`< 16 KB`)
