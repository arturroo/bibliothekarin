---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
status: Accepted
version: 1.0.0
story: 1.1.2
created_at: 2027-01-02
updated_at: 2027-01-02
---

# Business Requirements Document (BRD) — Story 1.1.2: Terraform `~> 7.0` Bootstrap, GCS Remote State & GitHub Actions WIF Authentication

**Parent Traceability:**
- Roadmap: [ROADMAP.md](../../ROADMAP.md) — Epic 1, Feature 1.1
- Backlog: [BACKLOG.md](../../BACKLOG.md) — Story 1.1.2
- Parent Architecture: [docs/ADR-000-system-architecture.md](../../docs/ADR-000-system-architecture.md) (Decision 5)
- Project BRD: [docs/BRD.md](../../docs/BRD.md)

---

## 1. Overview

### Problem Statement
Before provisioning any GCP resources for Minecraft Bibliothekarin ("Lydia") — such as billing circuit breakers, Firestore catalogs, Cloud Run voice agents, or BigQuery telemetry — the repository needs a reproducible, Zero-Trust Infrastructure-as-Code (IaC) foundation. Relying on ad-hoc manual console clicks or long-lived Service Account JSON keys introduces configuration drift, credential-leak risk, and blocks portable cloud-native development.

### Primary Goal
Establish a clean, modular **Terraform `~> 7.0`** foundation targeting the existing GCP project **`bibliothekarin` (`272209271457`)**, backed by a dedicated, versioned project-local GCS remote state bucket (`EUROPE-WEST6`, UBLA + PAP enforced) and executed exclusively through a dedicated **GitHub Actions DAG workflow authenticated via Workload Identity Federation (WIF)** — using 100% short-lived OIDC tokens with strict Read-Only (`plan`) vs. Read-Write (`apply`) Service Account separation and zero static Service Account JSON keys.

### Secondary Goal (GDG Showcase)
Demonstrate a clean, reference-grade GCP DevSecOps bootstrap pattern for a **public** GitHub repository: project-isolated WIF pool (minimal blast radius), lean schema-only `variables.tf` paired with domain-split `*.auto.tfvars`, multi-job DAG workflow visualization, masked infrastructure identifiers, and hardened fork/branch protection.

---

## 2. Users, Stakeholders & Actors

| Actor | Role | Interaction Scope |
| :--- | :--- | :--- |
| **Artur (`arturroo` — Repo Owner & GCP Admin)** | Bootstrap Admin & Reviewer | Sole push/merge authority on the public repo. Executes the minimal one-time `gcloud` WIF/SA bootstrap prerequisites, reviews PR `terraform plan` output, and merges approved PRs into `main`. |
| **GitHub Actions — PR Runner (`sa-gha-tf-plan`, RO)** | Automated Plan Validator | Authenticates via short-lived OIDC token on pull requests from repository feature branches targeting `main` that touch `terraform/**` or `.github/workflows/terraform.yml`. Executes formatting, validation, and strictly read-only `terraform plan`. Never applies changes and never runs on external forks. |
| **GitHub Actions — `main` Merge Runner (`sa-gha-tf-apply`, RW)** | Automated IaC Deployer | Authenticates via short-lived OIDC token exclusively on merges (`push`) to `main` touching `terraform/**`. Executes serialized `terraform apply` against `bibliothekarin` and displays aggregated non-sensitive outputs. |
| **External Public Visitors / Forks** | Read-Only Viewers | Public read-only access to repository code; zero push access, zero access to GitHub Secrets, and zero automatic workflow execution or WIF authentication on fork PRs. |

---

## 3. Functional Requirements

### FR-1: Clean, Modular Terraform `~> 7.0` Baseline (`terraform/`)
- Provision the root Terraform configuration under `terraform/`:
  - `backend.tf` — Remote GCS state backend (`backend "gcs" {}`) wired via `-backend-config` at `terraform init` time (pointing to the dedicated project-local versioned state bucket from masked CI secrets rather than hardcoding state details in public logs).
  - `providers.tf` — Pins Terraform CLI version and `hashicorp/google` (`~> 7.0`), authenticating purely via Application Default Credentials (ADC / WIF OIDC) with **no** `credentials = file(...)` block and no JSON key variables.
  - `variables.tf` — Lean variable declarations (strict types and descriptions only; no monolithic hardcoded environment maps).
  - `terraform.tfvars` — Non-sensitive baseline configuration (e.g., default `region`, enabled API list). Domain-specific `*.auto.tfvars` and reusable `terraform/modules/*` are added cleanly in the future stories that need them.
  - `main.tf` — Core project data source (`data "google_project" "current"`) and declarative API enablement.
  - `outputs.tf` — Standardized output aggregation contract: every future module under `terraform/modules/*` MUST expose its own essential non-sensitive outputs (`outputs.tf`), and root `outputs.tf` aggregates and displays them at the end of `terraform apply` in GHA logs (never exposing secrets, tokens, or masked identifiers; any sensitive output marked `sensitive = true`).
  - `.terraform.lock.hcl` — Committed provider dependency lockfile for deterministic CI runs across platforms.

### FR-2: Core GCP API Enablement
- Declaratively enable the core GCP APIs required by upcoming MVP Epics using `google_project_service` with `disable_on_destroy = false` (preventing accidental API teardown during refactors):
  - **MVP Workload APIs:** Vertex AI (`aiplatform.googleapis.com`), Cloud Run (`run.googleapis.com`), Firestore (`firestore.googleapis.com`), BigQuery (`bigquery.googleapis.com`), Secret Manager (`secretmanager.googleapis.com`), Artifact Registry (`artifactregistry.googleapis.com`).
  - **Bootstrap & IAM APIs:** One-time `gcloud` bootstrap enables the minimum APIs needed for WIF/Terraform startup (`iam.googleapis.com`, `iamcredentials.googleapis.com`, `sts.googleapis.com`, `cloudresourcemanager.googleapis.com`, `serviceusage.googleapis.com`, `storage.googleapis.com`), and Terraform keeps the managed set declaratively enabled (`disable_on_destroy = false`).

### FR-3: Project-Isolated Zero-Trust WIF & RO/RW Service Account Separation
- Host the **Workload Identity Pool & GitHub OIDC Provider directly inside `bibliothekarin` (`272209271457`)** to minimize blast radius (isolated from all other GCP projects).
- Provision WIF pool/provider and the two deployer Service Accounts via **minimal one-time manual `gcloud` bootstrap commands** (never giving `sa-gha-tf-apply` `roles/iam.workloadIdentityPoolAdmin` so CI cannot escalate its own trust policy):
  1. **`sa-gha-tf-plan` (Read-Only):** Bound via WIF to `arturroo/bibliothekarin` for pull requests; holds strictly read-only GCP viewer / security-reviewer roles and `roles/storage.objectViewer` on the project-local state bucket (`terraform plan -lock=false` on PRs).
  2. **`sa-gha-tf-apply` (Read-Write):** Bound via WIF strictly to `arturroo/bibliothekarin`, `refs/heads/main`, **and** `environment: gcp-apply` (enforced both in GitHub Environment protection and cryptographically in the GCP WIF binding); holds `roles/storage.objectUser` on the project-local state bucket plus the scoped project admin roles needed to enable APIs, manage Terraform IAM bindings, and provision future MVP resources.
- Allowlist exact, fully-qualified Service Account emails and exact GitHub repository/owner claims (zero wildcards).

### FR-4: Dedicated Path-Filtered GitHub Actions DAG Workflow (`.github/workflows/terraform.yml`)
- Isolate Terraform CI/CD into a **dedicated, path-filtered workflow** (`.github/workflows/terraform.yml`) triggered only on changes to `terraform/**` or `.github/workflows/terraform.yml` (separate least-privilege `id-token: write` permission boundary from `ci-quality-and-security.yml`).
- Structure the workflow as a **clean multi-job DAG** connected via `needs:` so GitHub's native **Workflow Visualization Graph** clearly renders every stage and gate:
  - Example DAG stages: `static-checks` (`fmt -check`, `validate`) → `terraform-plan` (runs on PRs from feature branches targeting `main` and on `main` pushes using RO `sa-gha-tf-plan`) → `terraform-apply` (runs **only** on `push` to `main` using RW `sa-gha-tf-apply` inside a protected GitHub Environment, outputting aggregated non-sensitive Terraform outputs).
- Enforce a GitHub Actions `concurrency` group (`cancel-in-progress: false` for `apply`) to serialize `main` applies and prevent GCS state-lock races.
- Support `workflow_dispatch` for controlled plan-only drift checks.

### FR-5: Actionable Error Diagnostics & Public-Repo Log Safety
- Every CI, WIF authentication, state-lock, or API-enablement failure must emit an **actionable error** clearly stating:
  1. What specifically failed and why (e.g., WIF claim mismatch, missing API, state lock conflict, or missing GitHub Secret),
  2. Where to inspect logs/configuration (exact job/step, GCP IAM/WIF resource, or repo settings), and
  3. A concrete remediation step so Artur can resolve it immediately.
- **Public-Repo & Fork Guardrails:** Actionable diagnostics run **exclusively for internal repository runs** (never on external fork PRs) and must never print sensitive values, raw tokens, or masked secret identifiers into public GHA logs.
- Document the exact one-time manual `gcloud` bootstrap steps and GitHub repo hardening settings cleanly for reproducibility.

---

## 4. Explicitly Out of Scope (Deferred to Subsequent Stories)

To keep Story 1.1.2 small, atomic, and auditable, the following are explicitly excluded:
- **Billing budget alerts (`CHF 5 / 15 / 25`) & Cloud Monitoring policies** → Story 1.2.1.
- **Firestore database creation (`FIRESTORE_NATIVE`) & Kallax/book schemas** → Story 2.1.1.
- **GCS photo buckets, Artifact Registry repositories, BigQuery datasets/tables, Cloud Run services, Secret Manager secrets, or `terraform/modules/*`** → Epics 2, 3, and 7.
- **Container image build/push pipelines** (immutable image digests passed from CI to Terraform; never Terraform `local-exec`) → Epic 3 (Story 3.2.1).
- **Firebase project attachment (`google_firebase_project` for `lydia.aiflows.ch`)** → Epic 6.

---

## 5. Non-Functional, Security & Cost Constraints

### Public-Repository & Zero-Trust Security Controls
- **Read-Only Public Access:** Because `arturroo/bibliothekarin` is public, GitHub enforces read-only access for non-collaborators by default (nobody else can push branches or merge). Reinforce with:
  1. **GitHub Actions Fork Approval Policy:** Enable *"Require approval for all outside collaborators"* so external fork PRs cannot trigger workflows automatically.
  2. **Branch Ruleset on `main`:** Require pull requests before merging; block force-pushes and deletion of `main`.
  3. **Workflow Repository Guard:** Gate all Terraform jobs on `github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository` and never use `pull_request_target`.
  4. **Cryptographic WIF Enforcement:** GCP WIF attribute condition strictly matches `assertion.repository == 'arturroo/bibliothekarin'` (plus `assertion.repository_owner_id`), and `sa-gha-tf-apply` additionally requires `refs/heads/main`.
- **Zero Static Credentials:** Zero Service Account JSON key files, zero `sa_json_google` variables, and zero static GCP key secrets in GitHub Actions.
- **Secret Masking in Public Logs:** Store sensitive/identifying deployment coordinates in GitHub Actions Secrets (`secrets.*`) so GitHub automatically redacts (`***`) them from public logs and withholds them from forks.
- **Least-Privilege Permissions:** Declare minimal `permissions` per job (`contents: read`, `id-token: write` only on GCP-authenticated jobs). Future Secret Manager bindings remain strictly resource-scoped via `google_secret_manager_secret_iam_member`.
- **Existing Security Baseline Compatibility:** All Terraform files and workflow YAML must pass [ci-quality-and-security.yml](../../.github/workflows/ci-quality-and-security.yml) (Gitleaks + Trivy IaC scan at `HIGH,CRITICAL`).

### Operational, Regional & Cost Constraints
- **Target Project:** Locked to `bibliothekarin` (project number `272209271457`).
- **Default Region:** `europe-west6` (Zurich, Switzerland) for baseline infrastructure; Vertex AI Live API regional overrides remain decoupled and deferred to Story 3.2.1.
- **Execution Performance:** PR DAG (`static-checks` → `terraform-plan`) completes cleanly in `<= 2 minutes` on `ubuntu-latest`.
- **Cost Impact:** `CHF 0.00 / month` incremental GCP spend (API enablement and tiny GCS state files incur negligible/zero cost).

---

## 6. Data Inputs, External Integrations & Environment Setup

### External Integrations
- **Google Cloud Storage (GCS Remote State):** Dedicated project-local versioned GCS bucket (`$TF_STATE_BUCKET`, `EUROPE-WEST6`, UBLA + PAP enforced) for Terraform state and locking.
- **Google Cloud IAM & Security Token Service (Project-Local WIF / OIDC):** Exchanges short-lived GitHub OIDC JWTs inside `bibliothekarin` for scoped RO (`sa-gha-tf-plan`) or RW (`sa-gha-tf-apply`) access tokens.
- **Google Cloud Service Usage API:** Enables and verifies target project APIs.
- **GitHub Actions OIDC Provider & Workflow Visualization Graph:** Issues signed OIDC tokens and renders the multi-job `needs:` DAG.

### GitHub Actions Secrets Contract (Auto-Masked in Public Logs, Zero Fork Exposure)
All 7 GCP and remote-state coordinates are stored as **GitHub Actions Secrets (`secrets.*`)** — never hardcoded in workflow YAML and automatically masked (`***`) in public GHA run logs (while non-sensitive `region = "europe-west6"` lives in `terraform/terraform.tfvars`):

- `$GCP_PROJECT_ID` — Target GCP project ID (passed via `TF_VAR_project_id`)
- `$GCP_PROJECT_NUMBER` — Target GCP project number
- `$TF_STATE_BUCKET` — Dedicated project-local GCS remote state bucket (`-backend-config="bucket=..."`)
- `$TF_STATE_PREFIX` — State prefix inside the bucket (`-backend-config="prefix=..."`)
- `$GCP_WIF_PROVIDER` — Fully-qualified Workload Identity Provider resource name inside `bibliothekarin`
- `$GCP_TERRAFORM_SA_PLAN` — Exact Read-Only Service Account email (`sa-gha-tf-plan@...`)
- `$GCP_TERRAFORM_SA_APPLY` — Exact Read-Write Service Account email (`sa-gha-tf-apply@...`)

---

## 7. Acceptance Criteria

- [ ] `terraform/` contains clean, formatted `backend.tf` (parameterized via `-backend-config`), `providers.tf` (`google ~> 7.0`, ADC only), `variables.tf` (schema-only), `terraform.tfvars`, `main.tf`, `outputs.tf` (non-sensitive output contract), and `.terraform.lock.hcl`.
- [ ] One-time manual `gcloud` bootstrap provisions the project-local WIF pool/provider and both `sa-gha-tf-plan` (RO) and `sa-gha-tf-apply` (RW) inside `bibliothekarin` (`272209271457`).
- [ ] Dedicated `.github/workflows/terraform.yml` renders as a clear multi-job **DAG** (`needs:`) in GitHub Actions Visualization Graph and triggers only on `terraform/**` or workflow changes.
- [ ] Opening a feature-branch PR targeting `main` runs `static-checks` → `terraform-plan` via RO `sa-gha-tf-plan` (`-lock=false`), with all `$GCP_*` / `$TF_STATE_*` secrets masked in logs and fork PRs blocked from execution.
- [ ] Merging the PR to `main` runs serialized `terraform-apply` via RW `sa-gha-tf-apply` (inside a protected GitHub Environment), enables all required core GCP APIs, and prints aggregated non-sensitive outputs.
- [ ] Re-running `terraform plan` immediately after merge reports **`No changes`** (zero drift).
- [ ] Existing [ci-quality-and-security.yml](../../.github/workflows/ci-quality-and-security.yml) (including Gitleaks and Trivy IaC scan) passes with zero `HIGH`/`CRITICAL` findings, and zero static SA JSON keys exist anywhere.

---

## 8. Locked Decisions Carried Into Story `ADR.md`

All five architectural directions were decided during BRD review and will be detailed with exact IAM roles, WIF attribute conditions, `gcloud` bootstrap scripts, and DAG job topology in `specs/s1-1-2-terraform-wif/ADR.md`:

1. **GCS Remote State:** Dedicated versioned state bucket inside `bibliothekarin` (`EUROPE-WEST6`, UBLA + PAP enforced, injected via `-backend-config` from GitHub Secrets) — zero cross-project blast radius.
2. **WIF Pool Location:** Directly inside `bibliothekarin` (`272209271457`) for minimal blast radius and clean project self-containment.
3. **RO/RW SA Separation:** Two dedicated Service Accounts — `sa-gha-tf-plan` (Read-Only for PRs) and `sa-gha-tf-apply` (Read-Write gated to `main`).
4. **Workflow Structure:** Dedicated, path-filtered `.github/workflows/terraform.yml` structured as a multi-job `needs:` DAG.
5. **Bootstrap Boundary:** Minimal one-time manual `gcloud` bootstrap commands for WIF pool/provider and deployer SAs (so CI cannot self-modify its own WIF trust policy).
