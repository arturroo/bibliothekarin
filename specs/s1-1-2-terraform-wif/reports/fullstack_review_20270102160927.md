# Code Review: Story 1.1.2 — Terraform `~> 7.0` Bootstrap, GCS Remote State & GitHub Actions WIF Authentication

**Reviewer:** Joi (Principal Google Fullstack, Data Engineering & ML Systems Perspective)  
**Author / Decision-Maker:** Artur Fejklowicz  
**Branch:** `feat/s1-1-2-terraform-wif` (uncommitted working tree)  
**Target Branch:** `origin/main`  
**Date:** 2027-01-02  
**Iteration:** 1 (Full Working Tree Review)  
**Status:** **Needs Work (1 P1 High-Priority Fix Recommended Before Executing Bootstrap)**

---

## 1. Executive Summary

Story 1.1.2 delivers a well-structured, Zero-Trust Terraform `~> 7.0` foundation for GCP project `bibliothekarin` (`272209271457`): parameterized GCS remote state (`backend "gcs" {}`), lean schema-only `variables.tf`, committed non-sensitive `terraform.tfvars` (14 sorted APIs, `europe-west6`), `linux_amd64`-only `.terraform.lock.hcl` (`hashicorp/google` `7.46.2`), a dedicated path-filtered 3-job GitHub Actions DAG (`.github/workflows/terraform.yml`), an idempotent PowerShell 5.1 bootstrap script (`bootstrap_wif.ps1`), and scoped `terraform/GEMINI.md` rules.

Local validation confirms clean HCL formatting/validity (`terraform fmt -check` and `terraform validate` pass via WSL), clean YAML parsing (`PyYAML`), clean PowerShell 5.1 AST parsing (`0` syntax errors), accurate `.gitignore` negation ordering, `GEMINI.md` under budget (`7,837` bytes vs. `16 KB` limit), and zero broken relative markdown links. No P0 critical blockers were found. One **P1** robustness bug in `bootstrap_wif.ps1` (`2>&1` merging `stderr` into machine-parsed `stdout`) should be fixed before running the bootstrap script, alongside three **P2** doc/validation items and six **P3** polish notes.

### Strengths & Architectural Highlights
* **Clean Zero-Trust WIF Separation:** Project-local pool/provider with exact `repository`, `repository_owner_id`, and `repository_id` CEL checks, guarded `attribute.repo_ref_env`, dual RO/RW SAs (`sa-gha-tf-plan` / `sa-gha-tf-apply`), `environment: gcp-apply` pinned to `refs/heads/main`, and top-level `permissions: {}` in [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L18).
* **Safe Terraform Plan/Apply Mechanics:** `terraform_wrapper: false` prevents wrapper corruption of exit codes and JSON output; `set -o pipefail` + `set +e` + `mktemp` (`EXIT` trap) handles `-detailed-exitcode` (`0`/`2`) cleanly; job-level `concurrency` (`cancel-in-progress: false`) serializes `main` applies without blocking concurrent PR plans.
* **Lean HCL & `.gitignore` Discipline:** [`terraform/main.tf`](../../../terraform/main.tf#L5-L12) sets `disable_on_destroy = false` and `disable_dependent_services = false`; [`terraform/outputs.tf`](../../../terraform/outputs.tf#L16-L26) marks `project_id`/`project_number` `sensitive = true`; `jq` filters fail-closed via `select(.value.sensitive == false)`; `.gitignore` negations verified via `git check-ignore -v`.
* **Valid `gcloud --flags-file` Structure:** [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L268-L277) follows GCP's documented YAML schema for `--issuer-uri`, `--attribute-mapping`, and `--attribute-condition`, avoiding `cmd.exe` quoting hazards.

---

## 2. Findings by Severity

```
+---------------------------------------------------------------------------------------+
| SEVERITY BREAKDOWN                                                                    |
|  - Severity 0 (P0 Critical / Blockers: Security, Crash, IaC, Data Loss): 0 findings   |
|  - Severity 1 (P1 High / Logic, Idempotency, Contracts):                 1 finding    |
|  - Severity 2 (P2 Medium / Cross-Doc Parity, Validation):                3 findings   |
|  - Severity 3 (P3 Low / UX Polish, Supply Chain, Minor Spec Drift):      6 findings   |
+---------------------------------------------------------------------------------------+
```

---

### P0 — Critical Blockers (Must Fix Before Merge)

None.

---

### P1 — High Priority (Logic, Idempotency & Runtime Robustness)

#### 1.1 `[PowerShell Bootstrap / Idempotency]` `Invoke-External` merges `stderr` into `stdout` (`2>&1`), corrupting exact-string and JSON parsing callers
* **File:** [`specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L75) (callers at [L254](../scripts/bootstrap_wif.ps1#L254), [L263](../scripts/bootstrap_wif.ps1#L263), [L305](../scripts/bootstrap_wif.ps1#L305), [L389](../scripts/bootstrap_wif.ps1#L389))
* **Root Cause:**
  ```powershell
  $rawOutput = & $FilePath @Arguments 2>&1
  $exitCode = $LASTEXITCODE
  ...
  $outputText = ($rawOutput | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
  ```
  Combining `stderr` and `stdout` into `$result.Output` works for error diagnostics, but three callers parse `$result.Output` as pure `stdout`:
  - Line 254: `elseif ($poolStateCheck.Output -eq "DELETED")` (and line 263 assumes any other text means `ACTIVE`).
  - Line 305: `if ($provStateCheck.Output -eq "DELETED")`.
  - Line 389: `$existingPolicies = ($policiesResp.Output | ConvertFrom-Json).branch_policies`.
* **Impact:** On Windows PowerShell 5.1, any informational `stderr` line from `gcloud` (update banner, deprecation warning) or `gh` (CLI notice) silently defeats the `"DELETED"` equality checks—skipping `undelete` on soft-deleted WIF pools/providers—and breaks `ConvertFrom-Json` with `Invalid JSON primitive` during idempotent Environment setup.
* **Remediation:** Separate `ErrorRecord` objects from standard output inside `Invoke-External`, returning `StdOut`, `StdErr`, and combined `Output` (for diagnostics). Switch the three machine-parsed callers to `.StdOut`, and explicitly check `elseif ($poolStateCheck.StdOut -eq "ACTIVE")` with an actionable throw for unexpected states:
  ```powershell
  $stdoutLines = New-Object System.Collections.Generic.List[string]
  $stderrLines = New-Object System.Collections.Generic.List[string]
  foreach ($item in $rawOutput) {
      if ($item -is [System.Management.Automation.ErrorRecord]) {
          $stderrLines.Add($item.ToString()) | Out-Null
      }
      else {
          $stdoutLines.Add($item.ToString()) | Out-Null
      }
  }
  $result = [PSCustomObject]@{
      ExitCode = $exitCode
      StdOut   = ($stdoutLines -join [Environment]::NewLine).Trim()
      StdErr   = ($stderrLines -join [Environment]::NewLine).Trim()
      Output   = ($stdoutLines + $stderrLines -join [Environment]::NewLine).Trim()
  }
  ```

---

### P2 — Medium Priority (Cross-Doc Parity & Safety Validation)

#### 2.1 `[Docs / Architecture Parity]` Stale "central Terraform state prefix" reference in `ADR-000`
* **File:** [`docs/ADR-000-system-architecture.md`](../../../docs/ADR-000-system-architecture.md#L127)
* **Issue:** The Delegated Story-Level ADR Register row for Story 1.1.2 still says `"resolve WIF pool/provider bindings and central Terraform state prefix"`, contradicting Decision 5, `GEMINI.md` line 85, and Story 1.1.2's accepted ADR/PRD which locked a **dedicated project-local versioned GCS bucket** (`af-bibliothekarin-tfstate`).
* **Fix:** Update line 127 to reference `"dedicated project-local versioned GCS state bucket"` (resolved in `specs/s1-1-2-terraform-wif/ADR.md`).

#### 2.2 `[PowerShell Bootstrap / Safety]` `-ProjectId` and `-ProjectNumber` are not cross-validated
* **File:** [`specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L23-L24) (consumed at [L324](../scripts/bootstrap_wif.ps1#L324), [L336-L337](../scripts/bootstrap_wif.ps1#L336-L337))
* **Issue:** Overriding `-ProjectId` without also passing `-ProjectNumber` silently builds WIF provider paths and `principalSet://` IAM bindings using the default `272209271457`.
* **Fix:** In pre-flight checks, run `gcloud projects describe $ProjectId --format=value(projectNumber)` (reading `.StdOut`) and throw an actionable error if the returned project number does not equal `$ProjectNumber`.

#### 2.3 `[Docs / Directory Map]` `GEMINI.md` still marks `terraform/` as `*(Planned)*`
* **File:** [`GEMINI.md`](../../../GEMINI.md#L39)
* **Issue:** Story 1.1.2 creates `terraform/`, while line 40 already removed `*(Planned)*` from `.github/workflows/`.
* **Fix:** Remove `*(Planned)*` from line 39 so the directory map reflects the live repo.

---

### P3 — Low Priority (UX Polish, Supply-Chain Hardening & Minor Spec Drift)

#### 3.1 Missing-secret error reports env var name `TF_VAR_project_id` instead of GitHub Secret name `GCP_PROJECT_ID`
* **File:** [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L80-L87), [L171-L178](../../../.github/workflows/terraform.yml#L171-L178)
* **Issue:** Both pre-flight secret checks report `TF_VAR_project_id` when missing, while operators in `Settings -> Secrets and variables -> Actions` must configure `GCP_PROJECT_ID`.
* **Fix:** Display `GCP_PROJECT_ID` (e.g., map `TF_VAR_project_id` to `GCP_PROJECT_ID` in the missing list).

#### 3.2 Mutable major action tags on jobs holding `id-token: write`
* **File:** [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L33-L36), [L91-L100](../../../.github/workflows/terraform.yml#L91-L100), [L182-L191](../../../.github/workflows/terraform.yml#L182-L191)
* **Issue:** `actions/checkout@v7`, `google-github-actions/auth@v3`, and `hashicorp/setup-terraform@v4` use mutable major tags (consistent with PRD and `ci-quality-and-security.yml`).
* **Fix:** Consider pinning full commit SHAs with version comments (managed by Dependabot) before public GDG showcase.

#### 3.3 Hardcoded repository string in WIF pool description
* **File:** [`specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L246)
* **Issue:** `--description=Project-local OIDC pool for arturroo/bibliothekarin CI/CD` hardcodes the repo instead of interpolating `$GitHubRepo`.
* **Fix:** Use `"--description=Project-local OIDC pool for $GitHubRepo CI/CD"`.

#### 3.4 `gh secret set --body` places values on Windows command line
* **File:** [`specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L425)
* **Issue:** Low risk here since all 7 values are non-cryptographic coordinates (project ID/number, bucket, prefix, WIF path, SA emails). Avoid reusing `--body` for real secrets/tokens in future scripts; stream UTF-8 without trailing `\r\n` via `System.Diagnostics.Process` stdin instead.

#### 3.5 Singular `"the deployer SA"` wording in `BACKLOG.md`
* **File:** [`BACKLOG.md`](../../../BACKLOG.md#L26)
* **Issue:** Story 1.1.2 actually provisions dual RO/RW SAs (`sa-gha-tf-plan` and `sa-gha-tf-apply`).
* **Fix:** Update wording to `"dual RO/RW deployer SAs (sa-gha-tf-plan / sa-gha-tf-apply)"`.

#### 3.6 Minor PRD snippet drift (`/tmp/tfplan.log` vs. `mktemp`) & `jq` cell escaping
* **Files:** [`specs/s1-1-2-terraform-wif/PRD.md`](../PRD.md#L173), [`.github/workflows/terraform.yml`](../../../.github/workflows/terraform.yml#L116-L117), [L214-L222](../../../.github/workflows/terraform.yml#L214-L222)
* **Issue:** The implemented workflow rightly improves on the PRD snippet by using `mktemp` + `EXIT` trap instead of fixed `/tmp/tfplan.log`. Also, the `jq` markdown table renderer does not escape literal `|` or `` ` `` in future arbitrary string outputs (safe for current region/API names).
* **Fix:** Optionally update PRD line 173 to match `mktemp`.

---

## 3. Recommended Additions to `GEMINI.md`

### 3.1 Proposals for Global `GEMINI.md` (`~/.gemini/GEMINI.md`)
None — existing global rules (PowerShell 5.1, Actionable Errors, Zero-Trust IAM) already cover the root causes cleanly.

### 3.2 Proposals for Project `terraform/GEMINI.md`
*(No root `GEMINI.md` bloat needed.)*
> - **Separate `stdout`/`stderr` When Parsing CLI Output in PowerShell:** Never parse `2>&1` combined output for exact string equality or `ConvertFrom-Json`; split `ErrorRecord` objects into `StdErr` and parse `StdOut` only.

---

## 4. Verification & Validation Checklist

- [x] `terraform -chdir=terraform fmt -check -recursive -diff` passed (WSL `terraform`)
- [x] `terraform -chdir=terraform validate -no-color` passed (`Success! The configuration is valid.`)
- [x] `PyYAML` parsed `.github/workflows/terraform.yml` (`static-checks`, `terraform-plan`, `terraform-apply`)
- [x] PowerShell 5.1 AST parser validated `bootstrap_wif.ps1` (`0` syntax errors)
- [x] `git check-ignore -v` verified `.gitignore` negation ordering for `terraform.tfvars`, `*.auto.tfvars`, `*.local.tfvars`, `*.local.auto.tfvars`
- [x] Relative markdown link check across all modified/new docs (`Broken links: NONE`)
- [x] Root `GEMINI.md` size check (`7,837` bytes, well under `16 KB`)
- [ ] Fix P1 `Invoke-External` `StdOut`/`StdErr` separation in `bootstrap_wif.ps1` and re-run PS AST check
- [ ] Execute `bootstrap_wif.ps1`, apply 2 GitHub Web UI hardening settings, open PR to verify `static-checks` -> `terraform-plan` DAG + `ci-quality-and-security.yml`
- [ ] Merge to `main` and verify `terraform-apply` DAG + zero-drift `workflow_dispatch` plan
