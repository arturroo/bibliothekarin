---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
status: "approved"
version: 1.1.0
story: 1.1.2
date: 2027-01-02
reviewers: Artur, Pre-Implementation Goldfish Auditor
adr: ADR.md
---

# Technical PRD — Story 1.1.2: Terraform `~> 7.0` Bootstrap, GCS Remote State & GitHub Actions WIF Authentication

## Context and Scope

Story 1.1.1 established the clean `main` baseline, Python `3.13.18` toolchain, and [ci-quality-and-security.yml](../../.github/workflows/ci-quality-and-security.yml) (Ruff, Mypy, Pytest, `pip-audit`, Bandit, Semgrep, Gitleaks, Trivy). The GCP project **`bibliothekarin`** (project number **`272209271457`**) is active with zero Service Accounts, zero Workload Identity Pools, and only default APIs enabled.

Story 1.1.2 delivers a 100% self-contained, Zero-Trust Infrastructure-as-Code foundation inside `bibliothekarin`:
1. A clean, modular **Terraform `~> 7.0`** root stack under `terraform/` with `linux_amd64`-only cryptographic provider pinning (`.terraform.lock.hcl`), schema-only `variables.tf`, versioned non-sensitive `terraform.tfvars`, and an aggregated non-sensitive `outputs.tf` contract.
2. Declarative enablement of all 14 core MVP and identity GCP APIs (`disable_on_destroy = false`, `disable_dependent_services = false`).
3. A **dedicated, path-filtered 3-job GitHub Actions DAG** (`.github/workflows/terraform.yml`) authenticating exclusively via **project-local Workload Identity Federation (WIF)** with strict **Read-Only (`sa-gha-tf-plan`) vs. Read-Write (`sa-gha-tf-apply`, cryptographically pinned to `main` + `gcp-apply` Environment)** separation, a dedicated versioned state bucket inside `bibliothekarin`, GitHub Secrets masking (7 secrets), and 4-layer public-repo fork defense.
4. An idempotent, human-executed one-time PowerShell 5.1 bootstrap script (`specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1`) + scoped `terraform/GEMINI.md` conventions.

Authoritative inputs: [BRD.md](BRD.md) and accepted [ADR.md](ADR.md) (incorporating all Pre-Implementation Goldfish Gate resolutions). Parent architecture: [docs/ADR-000-system-architecture.md](../../docs/ADR-000-system-architecture.md).

---

## Goals and Non-Goals

### Goals
* Provision clean root Terraform files under `terraform/` (`backend.tf`, `providers.tf`, `variables.tf`, `terraform.tfvars`, `main.tf`, `outputs.tf`, `.terraform.lock.hcl`, `GEMINI.md`).
* Enable all 14 core MVP and IaC/identity GCP APIs on `bibliothekarin` declaratively via `google_project_service` with `disable_on_destroy = false` and `disable_dependent_services = false`.
* Provide a reproducible one-time `gcloud` + `gh` bootstrap script (`specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1`) creating the dedicated versioned GCS state bucket (`$TF_STATE_BUCKET`, `EUROPE-WEST6`, UBLA + PAP enforced + versioning enabled), project-local WIF pool/provider, `sa-gha-tf-plan` (RO), `sa-gha-tf-apply` (RW), bucket-scoped `objectViewer` / `objectUser` IAM, GitHub Environment `gcp-apply`, and the 7 GitHub Actions Secrets.
* Deliver `.github/workflows/terraform.yml` rendering a clean 3-stage DAG (`static-checks` → `terraform-plan` → `terraform-apply`) in GitHub Actions Workflow Visualization Graph with actionable, public-log-safe error diagnostics and type-safe aggregated non-sensitive outputs on `apply`.
* Maintain 100% pass status on [ci-quality-and-security.yml](../../.github/workflows/ci-quality-and-security.yml) (Gitleaks + Trivy IaC scan) with zero static credentials anywhere.

### Non-Goals
* Billing budget alerts (`CHF 5 / 15 / 25`) and Cloud Monitoring alert policies (Story 1.2.1).
* Firestore database provisioning (`FIRESTORE_NATIVE`) or schemas (Story 2.1.1).
* GCS photo buckets, Artifact Registry repositories, BigQuery datasets/tables, Cloud Run services, Secret Manager secrets, or `terraform/modules/*` implementations (Epics 2, 3, 7).
* Container image build/push workflows (Epic 3, Story 3.2.1 — built in CI with immutable digests, never Terraform `local-exec`).
* Firebase project attachment (`google_firebase_project`) (Epic 6).

---

## The Design

### System Overview

```mermaid
flowchart LR
    subgraph GH["GitHub Public Repo (arturroo/bibliothekarin)"]
        PR["Feature Branch PR -> main"]
        Main["Push / Merge to main"]
        S1["Job 1: static-checks (No GCP Auth: fmt, validate)"]
        S2["Job 2: terraform-plan (RO OIDC, -lock=false)"]
        S3["Job 3: terraform-apply (RW OIDC, env: gcp-apply, serialized)"]
    end

    subgraph GCP["GCP Project: bibliothekarin (272209271457) — 100% Self-Contained"]
        WIF["Project-Local WIF Pool + OIDC Provider (repo + owner_id + repo_id)"]
        SAPlan["sa-gha-tf-plan (RO: viewer + securityReviewer)"]
        SAApply["sa-gha-tf-apply (RW: serviceUsageAdmin + viewer)"]
        StateBucket["Dedicated State Bucket ($TF_STATE_BUCKET, EUROPE-WEST6, UBLA, PAP, Versioning)"]
        APIs["google_project_service (14 Core MVP & Identity APIs)"]
    end

    PR --> S1
    Main --> S1
    S1 --> S2
    S2 -->|"main push only"| S3
    S2 -->|"OIDC JWT (repo match)"| WIF --> SAPlan
    S3 -->|"OIDC JWT (repo + refs/heads/main + gcp-apply)"| WIF --> SAApply
    SAPlan -->|"roles/storage.objectViewer"| StateBucket
    SAApply -->|"roles/storage.objectUser"| StateBucket
    SAApply --> APIs
```

### Interface & Configuration Contracts

#### 1. GitHub Actions Secrets Contract (7 Secrets — Auto-Masked in Public Logs, Zero Fork Exposure)
All 7 deployment coordinates are stored in GitHub Actions Repository Secrets (`secrets.*`) so GitHub redacts (`***`) every occurrence in public logs and withholds them from external forks. Non-sensitive `region = "europe-west6"` lives exclusively in `terraform/terraform.tfvars` (not in Secrets, preventing global redaction of `europe-west6` and preventing empty secret overrides):

| Secret Name | Purpose | Consumed By |
| :--- | :--- | :--- |
| `GCP_PROJECT_ID` | Target GCP project ID (`bibliothekarin`) | `TF_VAR_project_id` in `terraform-plan` & `terraform-apply` |
| `GCP_PROJECT_NUMBER` | Target GCP project number (`272209271457`) | Bootstrap verification / future modules |
| `TF_STATE_BUCKET` | Dedicated project-local GCS state bucket (`af-bibliothekarin-tfstate`) | `-backend-config="bucket=..."` |
| `TF_STATE_PREFIX` | State prefix inside bucket (`terraform/state`) | `-backend-config="prefix=..."` |
| `GCP_WIF_PROVIDER` | Full WIF provider resource path inside `bibliothekarin` | `google-github-actions/auth@v3` `workload_identity_provider` |
| `GCP_TERRAFORM_SA_PLAN` | Exact RO SA email (`sa-gha-tf-plan@...`) | `terraform-plan` `service_account` |
| `GCP_TERRAFORM_SA_APPLY` | Exact RW SA email (`sa-gha-tf-apply@...`) | `terraform-apply` `service_account` |

#### 2. Terraform Variable & Output Contracts
- **`terraform/variables.tf` (schema-only, strict validation):**
  - `project_id` (`string`, `sensitive = true`, validation: lowercase GCP project ID regex `^[a-z][a-z0-9-]{4,28}[a-z0-9]$`)
  - `region` (`string`, validation: non-empty GCP region regex `^[a-z]+-[a-z]+[0-9]+$`)
  - `enabled_apis` (`set(string)`, validation: every item ends with `.googleapis.com`)
- **`terraform/terraform.tfvars` (committed, non-sensitive only):**
  - `region = "europe-west6"`
  - `enabled_apis = [...]` (sorted alphabetically, 14 APIs):
    - `aiplatform.googleapis.com`
    - `artifactregistry.googleapis.com`
    - `bigquery.googleapis.com`
    - `cloudresourcemanager.googleapis.com`
    - `firestore.googleapis.com`
    - `iam.googleapis.com`
    - `iamcredentials.googleapis.com`
    - `logging.googleapis.com`
    - `monitoring.googleapis.com`
    - `run.googleapis.com`
    - `secretmanager.googleapis.com`
    - `serviceusage.googleapis.com`
    - `storage.googleapis.com`
    - `sts.googleapis.com`
- **`terraform/outputs.tf` (standardized non-sensitive aggregation contract):**
  - `default_region` (`value = var.region`, non-sensitive)
  - `enabled_apis` (`value = sort([for s in google_project_service.enabled : s.service])`, non-sensitive)
  - `enabled_apis_count` (`value = length(google_project_service.enabled)`, non-sensitive)
  - `project_id` (`value = data.google_project.current.project_id`, `sensitive = true`)
  - `project_number` (`value = data.google_project.current.number`, `sensitive = true`)
  - **Future module convention (codified in `terraform/GEMINI.md`):** Every module added under `terraform/modules/*` exposes its essential non-sensitive outputs in `outputs.tf`, aggregated by root `terraform/outputs.tf`. The `terraform-apply` summary step filters `terraform output -json` strictly via a type-safe `jq` query (`select(.value.sensitive == false)` with array-vs-scalar formatting) so sensitive outputs are **never** printed in plaintext.

### Data Model / Storage

- **Terraform State Backend (`terraform/backend.tf`):**
  ```hcl
  terraform {
    backend "gcs" {}
  }
  ```
  Parameterized exclusively at `terraform init` time via `-backend-config="bucket=..."` and `-backend-config="prefix=..."`.
- **Dedicated Project-Local State Bucket (`$TF_STATE_BUCKET`, created in `bibliothekarin` by bootstrap):**
  - Location: `EUROPE-WEST6`
  - Storage class: `STANDARD`
  - `uniform_bucket_level_access = true`
  - `public_access_prevention = "enforced"`
  - `versioning = true` (instant rollback protection for Terraform state)
  - Bucket-scoped IAM:
    - `sa-gha-tf-plan` → `roles/storage.objectViewer` (PR plans run with `-lock=false`, zero write access)
    - `sa-gha-tf-apply` → `roles/storage.objectUser` (object CRUD + list only; zero IAM/retention/bucket admin rights)

### Core Logic / Workflow DAG (`.github/workflows/terraform.yml`)

Triggers:
- `pull_request` (`branches: [main]`, `paths: ['terraform/**', '.github/workflows/terraform.yml']`)
- `push` (`branches: [main]`, `paths: ['terraform/**', '.github/workflows/terraform.yml']`)
- `workflow_dispatch` (manual plan-only drift check)

Top-level `permissions: {}` (deny-by-default; each job grants only its minimum required permissions).

Job DAG:
1. **`static-checks`**
   - `permissions: { contents: read }`
   - `if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository`
   - Steps: `actions/checkout@v7` → `hashicorp/setup-terraform@v4` (`terraform_version: "1.14.3"`, `terraform_wrapper: false`) → `terraform -chdir=terraform fmt -check -recursive -diff` → `terraform -chdir=terraform init -backend=false -input=false -lockfile=readonly` → `terraform -chdir=terraform validate`.
   - Actionable failure guidance naming exact remediation commands (`terraform -chdir=terraform fmt -recursive` or `terraform -chdir=terraform providers lock -platform=linux_amd64`).
2. **`terraform-plan`**
   - `needs: [static-checks]`
   - `permissions: { contents: read, id-token: write }`
   - `if: github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository`
   - Steps:
     1. Pre-flight check that all 5 required secrets (`GCP_WIF_PROVIDER`, `GCP_TERRAFORM_SA_PLAN`, `GCP_PROJECT_ID`, `TF_STATE_BUCKET`, `TF_STATE_PREFIX`) are non-empty — fails fast with actionable remediation pointing to `specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1` and Repo Settings → Secrets.
     2. `actions/checkout@v7`
     3. `google-github-actions/auth@v3` (`workload_identity_provider: ${{ secrets.GCP_WIF_PROVIDER }}`, `service_account: ${{ secrets.GCP_TERRAFORM_SA_PLAN }}`)
     4. `hashicorp/setup-terraform@v4` (`terraform_version: "1.14.3"`, `terraform_wrapper: false`)
     5. `terraform -chdir=terraform init -input=false -lockfile=readonly -backend-config="bucket=${TF_STATE_BUCKET}" -backend-config="prefix=${TF_STATE_PREFIX}"`
     6. Run `terraform plan` safely under `bash -e` with `pipefail`:
        ```bash
        set -o pipefail
        set +e
        terraform -chdir=terraform plan -lock=false -input=false -no-color -detailed-exitcode 2>&1 | tee /tmp/tfplan.log
        rc=$?
        set -e
        ```
        Treat `rc == 0` (No changes) and `rc == 2` (Changes planned) as success; on any other `rc` (`1`, etc.), emit actionable remediation covering WIF binding, bucket IAM (`objectViewer`), or missing API, and `exit "$rc"`.
     7. Write concise non-sensitive plan status (`No changes` vs `Changes planned` + `Plan: X to add, Y to change, Z to destroy` summary line only) to `$GITHUB_STEP_SUMMARY`.
3. **`terraform-apply`**
   - `needs: [terraform-plan]`
   - `if: github.event_name == 'push' && github.ref == 'refs/heads/main'`
   - `environment: gcp-apply`
   - `concurrency: { group: terraform-apply-bibliothekarin, cancel-in-progress: false }`
   - `permissions: { contents: read, id-token: write }`
   - Steps:
     1. Pre-flight check that all 5 required secrets (`GCP_WIF_PROVIDER`, `GCP_TERRAFORM_SA_APPLY`, `GCP_PROJECT_ID`, `TF_STATE_BUCKET`, `TF_STATE_PREFIX`) are non-empty.
     2. `actions/checkout@v7`
     3. `google-github-actions/auth@v3` (`workload_identity_provider: ${{ secrets.GCP_WIF_PROVIDER }}`, `service_account: ${{ secrets.GCP_TERRAFORM_SA_APPLY }}`)
     4. `hashicorp/setup-terraform@v4` (`terraform_version: "1.14.3"`, `terraform_wrapper: false`)
     5. `terraform -chdir=terraform init -input=false -lockfile=readonly -backend-config="bucket=${TF_STATE_BUCKET}" -backend-config="prefix=${TF_STATE_PREFIX}"`
     6. `terraform -chdir=terraform apply -auto-approve -input=false -no-color` (with actionable error guidance on state lock conflict, WIF `refs/heads/main:gcp-apply` claim mismatch, or missing IAM role).
     7. Render strictly non-sensitive outputs to job log and `$GITHUB_STEP_SUMMARY` using type-safe `jq`:
        ```bash
        terraform -chdir=terraform output -json | jq -r '
          to_entries[]
          | select(.value.sensitive == false)
          | "| `\(.key)` | " + (
              if (.value.value | type) == "array" then (.value.value | map("`\(.)`") | join(", "))
              elif (.value.value | type) == "object" then ("`" + (.value.value | tojson) + "`")
              else "`\(.value.value | tostring)`"
              end
            ) + " |"
        '
        ```

### Infrastructure / Deployment (One-Time Bootstrap Script)

`specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1` (idempotent Windows PowerShell 5.1 script executed manually once by Artur):
- **PowerShell 5.1 Safety Guarantees:**
  - Dedicated `Invoke-External` wrapper sets `$ErrorActionPreference = "Continue"` around native `gcloud`/`gh` calls (preventing informational `stderr` output from triggering `NativeCommandError`) and explicitly asserts `$LASTEXITCODE -eq 0` (emitting actionable errors on failure).
  - Writes all temporary YAML/JSON files strictly as UTF-8 **without BOM** using `[System.IO.File]::WriteAllText($path, $content, (New-Object System.Text.UTF8Encoding($false)))` and cleans them up in `try { ... } finally { ... }`.
  - Passes `--attribute-mapping` and `--attribute-condition` via `gcloud --flags-file=<temp.yaml>` so `cmd.exe` (`gcloud.cmd`) never strips quotes or splits on `&&`.
- **Parameters (with safe defaults, zero hardcoded secrets):**
  - `$ProjectId = "bibliothekarin"`, `$ProjectNumber = "272209271457"`, `$Region = "europe-west6"`
  - `$StateBucket = "af-bibliothekarin-tfstate"`, `$StatePrefix = "terraform/state"`
  - `$GitHubRepo = "arturroo/bibliothekarin"`, `$GitHubOwnerId = "4991895"`, `$GitHubRepoId = "1074191812"`
  - `$GitHubOidcIssuer = if ($env:GITHUB_OIDC_ISSUER) { $env:GITHUB_OIDC_ISSUER } else { "https://token.actions.githubusercontent.com" }`
- **Idempotent GCP Operations:**
  1. Enable the 6 bootstrap prerequisite APIs (`cloudresourcemanager`, `iam`, `iamcredentials`, `serviceusage`, `storage`, `sts`).
  2. Create dedicated state bucket `gs://$StateBucket` in `$Region` (`--uniform-bucket-level-access`, `--public-access-prevention`) if absent, and enforce `--versioning`, `--uniform-bucket-level-access`, `--public-access-prevention` on every run.
  3. Create WIF Pool `wif-pool-github` (`--location=global`) if absent; if `describe` returns `state: DELETED`, run `undelete` cleanly before proceeding.
  4. Create or update OIDC Provider `wif-prov-github` via `--flags-file=<temp.yaml>` containing:
     - `issuer-uri`: `$GitHubOidcIssuer`
     - `attribute-mapping`: `google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.repository_owner_id=assertion.repository_owner_id,attribute.ref=assertion.ref,attribute.job_workflow_ref=assertion.job_workflow_ref,attribute.repo_ref_env=assertion.repository + ':' + ('ref' in assertion ? assertion.ref : '') + ':' + ('environment' in assertion ? assertion.environment : '')`
     - `attribute-condition`: `assertion.repository == '$GitHubRepo' && assertion.repository_owner_id == '$GitHubOwnerId' && assertion.repository_id == '$GitHubRepoId' && assertion.job_workflow_ref.startsWith('$GitHubRepo/.github/workflows/terraform.yml@')`
     *(If `describe` returns `state: DELETED`, undelete first; if `ACTIVE`, update to ensure attribute mapping/condition stays synchronized.)*
  5. Create Service Accounts if absent:
     - `sa-gha-tf-plan` (`sa-gha-tf-plan@$ProjectId.iam.gserviceaccount.com`)
     - `sa-gha-tf-apply` (`sa-gha-tf-apply@$ProjectId.iam.gserviceaccount.com`)
  6. Bind `roles/iam.workloadIdentityUser`:
     - On `sa-gha-tf-plan`: `principalSet://iam.googleapis.com/projects/$ProjectNumber/locations/global/workloadIdentityPools/wif-pool-github/attribute.repository/$GitHubRepo`
     - On `sa-gha-tf-apply`: `principalSet://iam.googleapis.com/projects/$ProjectNumber/locations/global/workloadIdentityPools/wif-pool-github/attribute.repo_ref_env/$GitHubRepo:refs/heads/main:gcp-apply`
  7. Bind project-level IAM roles on `$ProjectId`:
     - `sa-gha-tf-plan`: `roles/viewer`, `roles/iam.securityReviewer`
     - `sa-gha-tf-apply`: `roles/viewer`, `roles/serviceusage.serviceUsageAdmin` (strict Story 1.1.2 least privilege; no unconditional `projectIamAdmin` or `serviceAccountAdmin`)
  8. Bind bucket-scoped IAM roles on `gs://$StateBucket`:
     - `sa-gha-tf-plan`: `roles/storage.objectViewer`
     - `sa-gha-tf-apply`: `roles/storage.objectUser`
- **Idempotent GitHub Operations (via `gh` CLI):**
  1. Create/update GitHub Environment `gcp-apply` via 2-step idempotent `gh api`:
     - Step 1a: `PUT repos/$GitHubRepo/environments/gcp-apply` piping JSON `{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}` via UTF-8 no-BOM `--input` file (ensures JSON booleans, not strings).
     - Step 1b: `GET repos/$GitHubRepo/environments/gcp-apply/deployment-branch-policies` and check whether `"main"` already exists; only if absent, `POST` `{"name":"main","type":"branch"}` (prevents HTTP `303` on re-run).
  2. Set all 7 GitHub Actions Secrets via `gh secret set <NAME> --repo $GitHubRepo --body $trimmedValue` (never printing secret values and never introducing `\r\n` trailing newlines).
  3. Print verification summary + the 2 manual GitHub Web UI hardening steps + reminder to wait ~60s for GCP IAM propagation before opening the first PR.

---

## Cross-Cutting Concerns

### Security
* **Zero Static Credentials:** No SA JSON keys, no `credentials = file(...)`, no `sa_json_google` variables.
* **4-Layer Public-Repo Protection:**
  1. GitHub Actions Setting: *"Require approval for all outside collaborators"*.
  2. Workflow Guard: `github.event.pull_request.head.repo.full_name == github.repository` (never `pull_request_target`).
  3. Cryptographic GCP WIF: Exact `repository`, `repository_owner_id`, `repository_id`, plus `refs/heads/main:gcp-apply` for `sa-gha-tf-apply`.
  4. GitHub Branch Ruleset on `main` + `gcp-apply` Environment restricted strictly to `main`.
* **100% Project-Local State Isolation:** Dedicated versioned state bucket inside `bibliothekarin`; `sa-gha-tf-plan` has `roles/storage.objectViewer` (`-lock=false`, zero write access); `sa-gha-tf-apply` has `roles/storage.objectUser` (zero IAM/retention/bucket admin rights).
* **No Self-Escalation:** `sa-gha-tf-apply` never holds `roles/iam.workloadIdentityPoolAdmin`, `roles/owner`, or `roles/editor`.
* **Public-Log Redaction:** All 7 identifying coordinates stored in `secrets.*`; `terraform output -json` filtered strictly to `sensitive == false` before printing. *(Cosmetic note: because `GCP_PROJECT_ID` equals `bibliothekarin`, GitHub Actions' global secret masker will also mask `bibliothekarin` → `***` in public repo paths like `arturroo/***` — this is expected and harmless.)*

### Observability
* GitHub Actions Workflow Visualization Graph renders the 3-job DAG (`static-checks` → `terraform-plan` → `terraform-apply`) plus the `gcp-apply` deployment Environment gate card.
* `$GITHUB_STEP_SUMMARY` displays concise plan status on PRs and aggregated non-sensitive Terraform outputs on `main` applies.
* GCP Cloud Audit Logs automatically record every STS token exchange, SA impersonation, and `serviceusage` mutation.

### Privacy / Compliance
* Zero personal/child data processed in Story 1.1.2.
* Default infrastructure region and state bucket location pinned to `europe-west6` (Zurich, Switzerland).

### Error Handling / Resilience
* Every failure path in `.github/workflows/terraform.yml` and `bootstrap_wif.ps1` exits non-zero with a structured actionable error naming: (1) what failed and why, (2) where to inspect logs/IAM/secrets, and (3) exact next step — without echoing secret values.
* `concurrency` (`cancel-in-progress: false`) on `terraform-apply` prevents mid-apply cancellations and stale `.tflock` locks.
* `google_project_service` sets `disable_on_destroy = false` and `disable_dependent_services = false` so refactors never accidentally disable active APIs.

### Performance / Scalability
* `static-checks` fails fast in `< 20s` with zero cloud auth overhead.
* Full PR DAG (`static-checks` → `terraform-plan`) completes in `<= 2 minutes` on `ubuntu-latest`.

---

## Edge Cases and Constraints

### Edge Cases
* **First-Run Empty State (`404`):** On the very first PR before `default.tfstate` exists, `sa-gha-tf-plan` queries `gs://$TF_STATE_BUCKET/$TF_STATE_PREFIX/default.tfstate`; with `roles/storage.objectViewer`, GCS returns `404 Not Found` (clean empty state) rather than `403 Forbidden`.
* **IAM Propagation Lag After Bootstrap:** Newly created GCP Service Accounts and WIF bindings can take 30–60 seconds to propagate across Google STS; `bootstrap_wif.ps1` prints a clear 60-second readiness note.
* **Already-Enabled APIs:** `bigquery`, `logging`, `monitoring`, `serviceusage`, and `storage` are already enabled on `bibliothekarin`; `google_project_service` in `hashicorp/google ~> 7.0` adopts them idempotently without manual `terraform import`.
* **Gitignore Negation Ordering:** Root `.gitignore` currently ignores `*.tfvars`; Story 1.1.2 adds `!terraform/terraform.tfvars` and `!terraform/*.auto.tfvars` **after** `*.tfvars`, followed by `*.local.tfvars` and `*.local.auto.tfvars` **after** those negations so local developer overrides remain ignored.
* **PowerShell 5.1 Native Command & Encoding Edge Cases:** Handled explicitly via `Invoke-External`, `--flags-file=<temp.yaml>`, UTF-8 no-BOM writer, WIF `state == ACTIVE` check, and `gh secret set --body` (no `\r\n`).
* **`terraform plan -detailed-exitcode`:** Handled explicitly via `set -o pipefail; set +e; ...; rc=$?; set -e` so exit code `2` succeeds while `1` fails loudly.
* **Global Masking of `bibliothekarin`:** Setting `GCP_PROJECT_ID=bibliothekarin` causes GitHub to mask `bibliothekarin` as `***` throughout workflow logs (`arturroo/***`); purely cosmetic and confirms redaction is active.

### Constraints
* Terraform CLI pinned to `1.14.3` in CI (matching local `linux_amd64` WSL installation) with `required_version = ">= 1.14.0, < 2.0.0"` and `hashicorp/google ~> 7.0`.
* `.terraform.lock.hcl` pins **`linux_amd64` only** and CI enforces `-lockfile=readonly`.
* Local Linux/WSL commands run from the repository root (e.g., `~/git/arturroo/bibliothekarin` or the current working directory — never hardcoding host OS usernames or absolute `/mnt/...` paths in committed docs or scripts).
* Root [GEMINI.md](../../GEMINI.md) stays strictly `< 16 KB`; Terraform-specific reusable rules live in scoped `terraform/GEMINI.md`.

---

## Implementation Plan

### Phases / Milestones

| Phase | Scope | Deliverable | Estimate |
| :--- | :--- | :--- | :--- |
| 1 | `.gitignore` & Terraform root scaffold | Updated `.gitignore`, `terraform/{backend,providers,variables,main,outputs}.tf`, `terraform/terraform.tfvars`, `terraform/GEMINI.md` | 15 min |
| 2 | `linux_amd64` provider lockfile & local validation | Committed `terraform/.terraform.lock.hcl` + passing `fmt`, `init -backend=false -lockfile=readonly`, `validate` via WSL | 10 min |
| 3 | Bootstrap script & 3-job DAG workflow | `specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1` + `.github/workflows/terraform.yml` | 20 min |
| 4 | Human-executed one-time bootstrap & GitHub hardening | Dedicated state bucket, WIF pool/provider, RO/RW SAs, `gcp-apply` Environment, 7 Secrets, Fork approval + `main` ruleset | 15 min |
| 5 | End-to-end PR & `main` merge verification | Green PR DAG (`static-checks` → `terraform-plan`), green `main` DAG (`terraform-apply`), zero-drift `workflow_dispatch` `plan`, green `ci-quality-and-security.yml` | 15 min |

### Dependencies
* Existing GCP project `bibliothekarin` (`272209271457`).
* Authenticated `gcloud` (with Owner/IAM Admin permissions on `bibliothekarin`) and `gh` CLI (with `repo` scope) on Artur's machine for Phase 4.
* Local `terraform` (`1.14.3` on `linux_amd64` in WSL) for Phase 2 lockfile generation.

### Risks and Mitigations

| Risk | Impact | Likelihood | Mitigation |
| :--- | :---: | :---: | :--- |
| Global bucket name collision on `af-bibliothekarin-tfstate` | L | L | Bucket name is parameterized (`$StateBucket`) in `bootstrap_wif.ps1` and passed via `TF_STATE_BUCKET` secret. |
| Sensitive output accidentally printed to public GHA log | H | L | Mark `project_id`/`project_number` `sensitive = true`, store all 7 coords in `secrets.*`, and filter `terraform output -json` via type-safe `jq` `select(.value.sensitive == false)`. |
| Gitleaks or Trivy IaC scan flags `.terraform.lock.hcl` or `terraform/*.tf` | M | L | Follow Trivy-clean patterns and verify `ci-quality-and-security.yml` passes cleanly on PR #2. |

---

## Success Criteria

* PR touching `terraform/**` renders a 3-node DAG in GitHub Actions with `static-checks` (green) → `terraform-plan` (green, RO SA, `-lock=false`, `<= 2 min`) → `terraform-apply` (skipped on PR).
* Merging PR to `main` executes all 3 DAG stages green, enables all 14 core APIs on `bibliothekarin`, and outputs aggregated non-sensitive Terraform outputs (`default_region`, `enabled_apis`, `enabled_apis_count`) with all 7 secrets redacted (`***`).
* Immediate re-run of `workflow_dispatch` (`terraform-plan`) reports **`No changes`** (exit code `0`).
* [ci-quality-and-security.yml](../../.github/workflows/ci-quality-and-security.yml) passes with zero Gitleaks or Trivy `HIGH`/`CRITICAL` findings, and zero static SA JSON keys exist anywhere.

---

## Open Questions

None — all architectural, security, and Pre-Implementation Goldfish Gate findings are resolved and locked in [ADR.md](ADR.md) and this PRD.

---

## Implementation Spec

> This section is consumed by the AI coding agent executing implementation against this PRD.

### File Structure

```text
.gitignore                                         # Add !terraform/terraform.tfvars & !terraform/*.auto.tfvars (before *.local.tfvars)
.github/
  workflows/
    terraform.yml                                  # Dedicated path-filtered 3-job DAG workflow
terraform/
  .terraform.lock.hcl                              # Committed linux_amd64-only cryptographic provider lockfile
  GEMINI.md                                        # Scoped IaC conventions (< 30 lines)
  backend.tf                                       # Empty backend "gcs" {} parameterized via -backend-config
  main.tf                                          # data "google_project" "current" + google_project_service.enabled
  outputs.tf                                       # Aggregated non-sensitive outputs + sensitive project refs
  providers.tf                                     # required_version >= 1.14.0,<2.0.0; hashicorp/google ~> 7.0; ADC only
  terraform.tfvars                                 # Committed non-sensitive baseline (region + 14 enabled_apis)
  variables.tf                                     # Lean schema-only declarations with validation blocks
specs/
  s1-1-2-terraform-wif/
    BRD.md                                         # Accepted
    ADR.md                                         # Accepted
    PRD.md                                         # Approved (this document)
    scripts/
      bootstrap_wif.ps1                            # Idempotent one-time Windows PowerShell 5.1 bootstrap script
```

### Technology Stack
* **Terraform:** CLI `1.14.3` (`required_version = ">= 1.14.0, < 2.0.0"`), provider `hashicorp/google ~> 7.0` (exact version & `linux_amd64` SHA-256 hashes locked in `terraform/.terraform.lock.hcl`).
* **GitHub Actions:** `actions/checkout@v7`, `google-github-actions/auth@v3`, `hashicorp/setup-terraform@v4` (`terraform_version: "1.14.3"`, `terraform_wrapper: false`), `jq` (pre-installed on `ubuntu-latest`).
* **Bootstrap Scripting:** Windows PowerShell 5.1 (`bootstrap_wif.ps1`) invoking `gcloud` and `gh` CLI (strict PowerShell 5.1 syntax: `;` chaining, `Invoke-External` wrapper with `$ErrorActionPreference = "Continue"` + `$LASTEXITCODE` checks, UTF-8 no-BOM file writer, `--flags-file` for WIF provider CEL expressions).
* **Python Baseline:** Existing `3.13.18` (`uv`) in root `pyproject.toml` remains unchanged (zero new Python runtime code in Story 1.1.2).

### Coding Standards
* Follow [GEMINI.md](../../GEMINI.md) and scoped `terraform/GEMINI.md`:
  - Strictly `terraform fmt -check -recursive` clean (2-space HCL indentation).
  - Zero `credentials = file(...)` blocks or static key variables anywhere in `terraform/`.
  - `google_project_service` must set `disable_on_destroy = false` and `disable_dependent_services = false`.
  - Every actionable error message in `.github/workflows/terraform.yml` and `bootstrap_wif.ps1` must state (1) what failed and why, (2) where to inspect, and (3) exact next step — without echoing secret values.
  - All markdown links strictly relative (never `file:///`).
  - All YAML workflows declare explicit minimal `permissions` per job and top-level `permissions: {}`.
* **Verification Gate Before Commit (run from repository root, e.g. `~/git/arturroo/bibliothekarin`):**
  - `terraform -chdir=terraform fmt -check -recursive -diff`
  - `terraform -chdir=terraform init -backend=false -input=false -lockfile=readonly && terraform -chdir=terraform validate`
  - PowerShell 5.1 AST syntax check on `specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1` (`[System.Management.Automation.Language.Parser]::ParseFile(...)`)
  - `uv run ruff check .` and `uv run pytest -v` (zero regressions)

### Step-by-Step Implementation Order

1. **Update `.gitignore`:** Under `# Terraform`, place `!terraform/terraform.tfvars` and `!terraform/*.auto.tfvars` immediately **after** `*.tfvars`, followed by `*.local.tfvars` and `*.local.auto.tfvars` **after** the negations.
2. **Create `terraform/` core files:** Write `backend.tf`, `providers.tf`, `variables.tf`, `terraform.tfvars`, `main.tf`, `outputs.tf`, and scoped `terraform/GEMINI.md`.
3. **Generate `linux_amd64`-only lockfile:** From the repository root (`~/git/arturroo/bibliothekarin`), run `terraform -chdir=terraform providers lock -platform=linux_amd64`, then verify `fmt -check`, `init -backend=false -lockfile=readonly`, and `validate` pass cleanly.
4. **Create `.github/workflows/terraform.yml`:** Implement the 3-job DAG (`static-checks` → `terraform-plan` → `terraform-apply`) with fork guard, secret presence validation (5 required secrets per job), `set -o pipefail` + `-detailed-exitcode` handling, type-safe `jq` non-sensitive output summary, `gcp-apply` Environment, `concurrency`, and actionable error traps.
5. **Create `specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1`:** Implement the idempotent PowerShell 5.1 bootstrap script with `Invoke-External`, UTF-8 no-BOM file helper, dedicated versioned GCS state bucket creation, `--flags-file` WIF provider setup (`attribute.repo_ref_env`), `state == ACTIVE` undelete handling, RO/RW SA creation + `objectViewer`/`objectUser` bucket bindings, 2-step idempotent `gh api` `gcp-apply` Environment creation, and `gh secret set --body` for all 7 secrets; validate syntax via PowerShell AST parser.
6. **Run local pre-flight checks:** Verify HCL fmt/validate/lockfile, PowerShell parser check, Python baseline tests, and `git status` / `git diff` hygiene (zero static keys, zero hardcoded secrets).
7. **Human Bootstrap & Live CI Verification (see Out-of-Scope below):** Artur executes `bootstrap_wif.ps1`, enables the 2 GitHub Web UI hardening settings, opens PR targeting `main` to verify the PR DAG + `ci-quality-and-security.yml`, merges to `main` to verify `terraform-apply` DAG + non-sensitive outputs, and runs a `workflow_dispatch` plan verifying `No changes`.

### Acceptance Criteria (Testable)

* [ ] `.gitignore` tracks `terraform/terraform.tfvars` and `terraform/*.auto.tfvars` while ignoring `*.local.tfvars`, `*.local.auto.tfvars`, `*.tfstate*`, `*.tfplan`, and `.terraform/`.
* [ ] `terraform/` contains `backend.tf`, `providers.tf` (`google ~> 7.0`, ADC only), `variables.tf` (schema + validations only), `terraform.tfvars` (`region = "europe-west6"` + 14 sorted APIs), `main.tf`, `outputs.tf` (non-sensitive region/APIs + `sensitive = true` project refs), `.terraform.lock.hcl` (`linux_amd64` only), and `GEMINI.md`.
* [ ] `terraform -chdir=terraform fmt -check -recursive` and `terraform -chdir=terraform init -backend=false -lockfile=readonly && terraform -chdir=terraform validate` pass with exit code `0`.
* [ ] `specs/s1-1-2-terraform-wif/scripts/bootstrap_wif.ps1` parses with zero PowerShell 5.1 syntax errors, uses `Invoke-External` + UTF-8 no-BOM + `--flags-file`, provisions dedicated versioned state bucket + WIF `attribute.repo_ref_env` + `objectViewer`/`objectUser`, and is safely re-runnable (idempotent).
* [ ] `.github/workflows/terraform.yml` defines a 3-job `needs:` DAG (`static-checks` → `terraform-plan` → `terraform-apply`), top-level `permissions: {}`, fork guard on all jobs, `set -o pipefail` `-detailed-exitcode` handling, `environment: gcp-apply` + `concurrency` on `apply`, and type-safe `jq` filtering strictly to `sensitive == false`.
* [ ] PR targeting `main` executes `static-checks` ✓ → `terraform-plan` ✓ (RO SA, `-lock=false`, `<= 2 min`) with `terraform-apply` skipped and zero secret leakage in logs.
* [ ] Merge to `main` executes `static-checks` ✓ → `terraform-plan` ✓ → `terraform-apply` ✓ (RW SA), enables all 14 APIs on `bibliothekarin`, and prints aggregated non-sensitive outputs in `$GITHUB_STEP_SUMMARY`.
* [ ] Post-merge `workflow_dispatch` plan reports **`No changes`** (exit code `0`).
* [ ] [ci-quality-and-security.yml](../../.github/workflows/ci-quality-and-security.yml) passes with zero Gitleaks or Trivy `HIGH`/`CRITICAL` findings.

### Out-of-Scope for Agent (Human Required)

* **Executing `bootstrap_wif.ps1`:** Requires Artur's human GCP Owner/IAM Admin and GitHub Admin session to create the dedicated versioned state bucket, WIF pool/provider, RO/RW SAs, `gcp-apply` Environment, and 7 GitHub Secrets.
* **GitHub Web UI Public-Repo Hardening (2 clicks):**
  1. *Settings → Actions → General → Fork pull request workflows from outside collaborators* → select **"Require approval for all outside collaborators"**.
  2. *Settings → Rules → Rulesets* → create/verify `main` protection ruleset (require PR before merging, block force-push, block branch deletion).
* **PR Review & Merge to `main`:** Artur reviews the PR `terraform plan` output and merges to trigger the live `terraform-apply` DAG stage.
