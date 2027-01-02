# Security Code Review — Iteration 2 Verification Pass (Story 1.1.2)

**Date:** 2027-01-02  
**Branch Reviewed:** `feat/s1-1-2-terraform-wif`  
**Baseline Report:** [security_review_20270102160927.md](security_review_20270102160927.md)  
**Overall Security Posture:** 🟢 **APPROVED (0 P0 | 0 P1 | 0 P2 | 0 P3 Open)**

---

## 1. Iteration 1 Finding Closure Matrix

| ID | Severity | Finding | Verification Evidence | Status |
| :--- | :--- | :--- | :--- | :--- |
| **SEC-01** | 🟠 P1 | Remove unconditional `projectIamAdmin` & `serviceAccountAdmin` from `sa-gha-tf-apply` | [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L375-L382) grants `sa-gha-tf-apply` only `roles/viewer` and `roles/serviceusage.serviceUsageAdmin`. [`ADR.md`](../ADR.md#L147) and [`PRD.md`](../PRD.md#L230) updated to match. *(Manual live GCP revocation commands surfaced below if bootstrap was previously run.)* | **Closed** |
| **SEC-02** | 🟠 P1 | Pin all GitHub Actions in `terraform.yml` to immutable 40-char SHAs | [`terraform.yml`](../../../.github/workflows/terraform.yml#L31-L37) (and jobs 2–3) pin `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1`, `hashicorp/setup-terraform@dfe3c3f87815947d99a8997f908cb6525fc44e9e # v4.0.1`, and `google-github-actions/auth@9f7340860df7cdfaba9f643d21e26ff0024a5e77 # v3.1.0`. Verified live via `gh api` tag refs. | **Closed** |
| **SEC-03** | 🟡 P2 | Map & constrain `attribute.job_workflow_ref` in WIF provider | [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L304-L306) maps `attribute.job_workflow_ref: "assertion.job_workflow_ref"` and enforces `assertion.job_workflow_ref.startsWith('$GitHubRepo/.github/workflows/terraform.yml@')` in `--attribute-condition`. | **Closed** |
| **SEC-04** | 🟡 P2 | Parameter `[ValidatePattern]` & strict `$GitHubOidcIssuer` pinning | [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L24-L69) applies strict `[ValidatePattern(...)]` to all 13 parameters and hardcodes `$GitHubOidcIssuer = "https://token.actions.githubusercontent.com"` (removed `$env:GITHUB_OIDC_ISSUER` override). | **Closed** |
| **SEC-05** | 🟡 P2 | Add `persist-credentials: false` to all `actions/checkout` steps | [`terraform.yml`](../../../.github/workflows/terraform.yml#L32-L33), [`L91-L92`](../../../.github/workflows/terraform.yml#L91-L92), and [`L177-L178`](../../../.github/workflows/terraform.yml#L177-L178) all set `persist-credentials: false`. | **Closed** |
| **SEC-06** | 🟡 P2 | Stdin secret delivery, redacted `Invoke-External` fallback, non-destructive `gcp-apply` `PUT` | [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L119-L171) writes UTF-8 no-BOM stdin bytes (`Trim()`, zero `\r\n`, zero `argv`), never dumps raw `$Arguments` in `Invoke-External`, and [`L389-L415`](../scripts/bootstrap_wif.ps1#L389-L415) checks `GET` before `PUT` to preserve existing `gcp-apply` reviewers/timers. | **Closed** |
| **SEC-07** | 🔵 P3 | Tighten `enabled_apis` regex & guard `assertion.ref` | [`variables.tf`](../../../terraform/variables.tf#L27) validates `^[a-z0-9-]+\.googleapis\.com$`; [`bootstrap_wif.ps1`](../scripts/bootstrap_wif.ps1#L305) guards `'ref' in assertion ? assertion.ref : ''`. | **Closed** |

---

## 2. Targeted Deep Checks

### 2.1 `ProcessStartInfo` Quoting & Safety (`Set-GitHubSecretFromStdin`)
* **`UseShellExecute = $false`:** Invokes `gh.exe` directly via Win32 `CreateProcess` without `cmd.exe`, eliminating shell metacharacter interpretation.
* **Argument Safety:** `$psi.Arguments = "secret set $SecretName --repo $Repo"` receives only hardcoded `$secretsToSet` keys (`[A-Z0-9_]+`) and regex-validated `$GitHubRepo` (`^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$`), preventing space/quote splitting. (`ProcessStartInfo.ArgumentList` is unavailable in Windows PowerShell 5.1 / .NET Framework 4.x, so `$psi.Arguments` is the appropriate API.)
* **Stream Hygiene:** Writes `$Utf8NoBom.GetBytes($SecretValue.Trim())` directly to `StandardInput.BaseStream`, flushes, closes stdin (sending EOF cleanly without `\r\n` or BOM), reads `StandardError`, and calls `WaitForExit()`. *(Non-blocking note: `RedirectStandardOutput = $true` is unread, which is safe for `gh secret set` minimal output.)*

### 2.2 `job_workflow_ref` CEL Compatibility Across GitHub Actions Triggers
* **`pull_request` (to `main`):** GitHub OIDC emits `arturroo/bibliothekarin/.github/workflows/terraform.yml@refs/pull/<pr>/merge`, which matches `startsWith('arturroo/bibliothekarin/.github/workflows/terraform.yml@')` for `terraform-plan` (`sa-gha-tf-plan`), while `sa-gha-tf-apply` remains cryptographically blocked by `repo_ref_env` (`...:refs/heads/main:gcp-apply`).
* **`push` (`main`):** GitHub OIDC emits `arturroo/bibliothekarin/.github/workflows/terraform.yml@refs/heads/main`, satisfying both `startsWith(...)` and `repo_ref_env` (`refs/heads/main:gcp-apply`).
* **`workflow_dispatch`:** GitHub OIDC emits `arturroo/bibliothekarin/.github/workflows/terraform.yml@refs/heads/<branch>`, matching `startsWith(...)` for `terraform-plan` (`terraform-apply` is skipped by job `if:` condition).
* **Fail-Closed Semantics:** `startsWith` is standard GCP WIF CEL and rejects any other workflow path or missing claim.

### 2.3 Regression & Hygiene Checks
* **PowerShell 5.1 AST Check:** `[System.Management.Automation.Language.Parser]::ParseFile(...)` on `bootstrap_wif.ps1` returned `AST_OK` (zero syntax errors).
* **Secret / Local Path Scan:** Zero private keys, tokens, OS usernames, or absolute local paths (`C:\Users\`, `/home/`, `/mnt/`) in code/configs.
* **Operational Notes (Non-Blocking):**
  1. If `bootstrap_wif.ps1` was already executed prior to the SEC-01 fix, revoke the two removed roles manually on the live GCP project:
     ```powershell
     gcloud projects remove-iam-policy-binding bibliothekarin --member="serviceAccount:sa-gha-tf-apply@bibliothekarin.iam.gserviceaccount.com" --role="roles/resourcemanager.projectIamAdmin"
     gcloud projects remove-iam-policy-binding bibliothekarin --member="serviceAccount:sa-gha-tf-apply@bibliothekarin.iam.gserviceaccount.com" --role="roles/iam.serviceAccountAdmin"
     ```
  2. Informational carry-overs from SEC-08 (optional GCS noncurrent-version lifecycle rule in a follow-up, verifying Gitleaks on `.terraform.lock.hcl` during PR CI, and minor descriptive text in `PRD.md` lines 154/175/209/241 referencing earlier draft CLI flags) pose zero security risk.

---

## 3. Final Verdict

* **Remaining Findings:** **0 P0 | 0 P1 | 0 P2 | 0 P3**
* **Status:** **PASS — Ready for PR / Merge verification (after manual live GCP IAM revocation if bootstrap already ran).**
