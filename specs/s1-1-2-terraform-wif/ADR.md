---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
status: "accepted"
version: 1.0.0
story: 1.1.2
date: 2027-01-02
decision-makers: Artur
consulted: Joi
---

# Architecture Decision Record: Story 1.1.2 — Terraform `~> 7.0` Bootstrap, GCS Remote State & GitHub Actions WIF Authentication

## 1. Context

Minecraft Bibliothekarin (`bibliothekarin`, GCP project number `272209271457`) is an active, clean-slate GCP project (zero existing Service Accounts, zero Workload Identity Pools, and only default GCP APIs enabled) backed by a **public** GitHub repository (`arturroo/bibliothekarin`, `owner_id: 4991895`, `repo_id: 1074191812`, default branch `main`). Live reconnaissance also confirmed that the existing shared bucket `gs://af-terraform-states` has `versioning_enabled: false` and holds state for six sibling projects, motivating a 100% self-contained project-local state bucket with object versioning enabled from Day 1.

The architectural fitness function for Story 1.1.2 is a closed-loop, Zero-Trust IaC delivery pipeline where a pull request from a feature branch targeting `main` executes a read-only `terraform plan` in `<= 2 min` via short-lived OIDC tokens, merging to `main` executes a serialized `terraform apply` enabling the core MVP APIs, a subsequent `plan` reports zero drift (`No changes`), and zero static Service Account JSON keys exist anywhere.

Requirements baseline: [BRD.md](BRD.md). Parent architecture: [docs/ADR-000-system-architecture.md](../../docs/ADR-000-system-architecture.md).

---

## 2. Decision Summary (Executive Overview)

| # | Problem Statement | Chosen Option (Accepted) | Rationale |
|---|-------------------|--------------------------|-----------|
| 1 | WIF Pool Location & Bootstrap Boundary | Project-local WIF pool in `bibliothekarin` + minimal manual `gcloud` bootstrap | Minimizes cross-project blast radius and prevents CI from ever holding permissions to mutate its own trust policy. |
| 2 | GCS Remote State Scoping & PR Locking | Dedicated versioned state bucket inside `bibliothekarin` (`objectViewer` RO + `objectUser` RW) + PR `-lock=false` | Makes `bibliothekarin` 100% self-contained with zero cross-project blast radius, Day-1 state versioning, and write-free PR planning. |
| 3 | Deployer SA Permissions & Release Gate | Dual RO/RW SAs (`sa-gha-tf-plan` / `sa-gha-tf-apply`) + `gcp-apply` GitHub Environment (`main` only) | Enforces least-privilege separation between PR validation and `main` mutations while supporting Terraform API/IAM management. |
| 4 | CI/CD Workflow Structure, DAG & Public-Repo Safety | Dedicated path-filtered 3-job DAG (`.github/workflows/terraform.yml`) + GitHub Secrets masking + 4-layer fork defense | Renders a crisp Workflow Visualization Graph, isolates `id-token: write`, avoids storing sensitive `tfplan` artifacts, and hardens the public repo. |
| 5 | Configuration Layout, Module Outputs & Provider Pinning | Lean `variables.tf` + `terraform.tfvars` / `*.auto.tfvars`, aggregated non-sensitive `outputs.tf`, `linux_amd64`-only `.terraform.lock.hcl` | Eliminates monolithic variable files, gives clean apply visibility, and minimizes provider supply-chain surface strictly to `linux_amd64`. |

---

## 3. Detailed Decisions & Trade-Offs

### Decision 1: Project-Local WIF Pool & Manual One-Time `gcloud` Bootstrap

#### Problem & Drivers
GitHub Actions needs short-lived OIDC federation into `bibliothekarin` (`272209271457`) without static JSON keys. Hosting the Workload Identity Pool in a shared admin project risks cross-project blast radius, while managing the WIF pool itself inside the root Terraform stack requires granting the CI deployer SA `roles/iam.workloadIdentityPoolAdmin` (self-escalation risk).

#### Considered Options

##### Option 1.1: Project-Local WIF Pool (`bibliothekarin`) Provisioned via Minimal Manual `gcloud` Bootstrap (ACCEPTED)
* **Description**: Provision `wif-pool-github` and OIDC provider `wif-prov-github` (`https://token.actions.githubusercontent.com`) directly inside `bibliothekarin` (`272209271457`) using a documented, idempotent one-time `gcloud` bootstrap runbook. Enforce a strict CEL attribute condition matching exact repository, numeric owner ID, numeric repository ID, and workflow path (`assertion.repository == 'arturroo/bibliothekarin' && assertion.repository_owner_id == '4991895' && assertion.repository_id == '1074191812' && assertion.job_workflow_ref.startsWith('arturroo/bibliothekarin/.github/workflows/terraform.yml@')`), and map a guarded composite attribute `attribute.repo_ref_env = assertion.repository + ':' + ('ref' in assertion ? assertion.ref : '') + ':' + ('environment' in assertion ? assertion.environment : '')` so `sa-gha-tf-apply` is cryptographically bound strictly to `arturroo/bibliothekarin:refs/heads/main:gcp-apply` inside `terraform.yml`.
* **Data Engineering & Performance**: OIDC token exchange adds ~1–2s per authenticated job; zero persistent daemon or runtime overhead.
* **Cost & FinOps**: `CHF 0.00 / month` (GCP Workload Identity Federation is free).
* **Security & Reliability**: Smallest possible blast radius (confined strictly to `bibliothekarin`); `sa-gha-tf-apply` never receives `roles/iam.workloadIdentityPoolAdmin` and cannot alter its own trust policy. Binding `repository_id` and `repository_owner_id` defends against GitHub repo-rename/re-creation impersonation attacks.
* **Pros & Cons**:
  * Good, because trust boundaries are self-contained per project and cleanly auditable for GDG talks.
  * Good, because zero chicken-and-egg Terraform bootstrap complexity.
  * Bad / Trade-off, because one-time `gcloud` bootstrap commands live in a runbook/script rather than Terraform state.

##### Option 1.2: Central Shared WIF Pool or Terraform-Managed `bootstrap/` Stack (REJECTED)
* **Description**: Reuse a single shared WIF pool in another GCP project across all repos, or manage `google_iam_workload_identity_pool` inside Terraform.
* **Data Engineering & Performance**: Equivalent runtime token exchange performance.
* **Cost & FinOps**: `CHF 0.00 / month`.
* **Security & Reliability**: Central pool widens cross-project blast radius across `floralkaleidoskop` / `af-finanzen` / `af-aidevs`; root-Terraform-managed WIF forces granting `workloadIdentityPoolAdmin` to CI.
* **Pros & Cons**:
  * Good, because WIF configuration would be tracked in Terraform state.
  * Bad / Trade-off, because higher blast radius and self-escalation risk outweigh declarative tracking for a 2-resource one-time pool.

#### Consequences
* **Positive**: Zero cross-project WIF coupling; CI cannot modify its own OIDC provider or attribute conditions.
* **Negative / Trade-offs**: Bootstrap commands must be re-run manually only if migrating to a brand-new GCP project.
* **Confirmation**: Verified via `gcloud iam workload-identity-pools providers describe` asserting exact CEL condition and via green GitHub Actions OIDC exchange on PR (`sa-gha-tf-plan`) and `main` (`sa-gha-tf-apply`), plus negative verification that a non-`main` ref cannot impersonate `sa-gha-tf-apply`.

---

### Decision 2: Dedicated Project-Local Versioned GCS Remote State Bucket & Write-Free PR Planning

#### Problem & Drivers
Reusing the shared central bucket `gs://af-terraform-states` (which holds state for six sibling projects and currently has `versioning_enabled: false`) introduces cross-project blast radius and requires GCS folder/IAM workarounds because `api.getAttribute('storage.googleapis.com/objectListPrefix', '')` is restricted by GCP exclusively to Credential Access Boundaries (CAB), not standard bucket IAM policies. Hosting a dedicated state bucket inside `bibliothekarin` mirrors Decision 1's self-contained trust boundary and enables state versioning from Day 1.

#### Considered Options

##### Option 2.1: Dedicated Project-Local Versioned GCS State Bucket (`$TF_STATE_BUCKET` in `bibliothekarin`) + PR `terraform plan -lock=false` (ACCEPTED)
* **Description**: Provision a dedicated GCS state bucket (`af-bibliothekarin-tfstate`, `EUROPE-WEST6`) directly inside `bibliothekarin` during one-time bootstrap with `uniform_bucket_level_access: true`, `public_access_prevention: enforced`, and `versioning: true`. Keep `backend "gcs" {}` unparameterized in `terraform/backend.tf` and inject `-backend-config="bucket=${{ secrets.TF_STATE_BUCKET }}"` and `-backend-config="prefix=${{ secrets.TF_STATE_PREFIX }}"` (`terraform/state`) at `terraform init`. Bind bucket-scoped least-privilege IAM directly on `$TF_STATE_BUCKET`:
  - **`sa-gha-tf-plan`:** `roles/storage.objectViewer` (PRs run with `terraform plan -lock=false`, zero write access anywhere).
  - **`sa-gha-tf-apply`:** `roles/storage.objectUser` (strictly object CRUD + list; zero IAM/retention/bucket admin rights).
* **Data Engineering & Performance**: Native `storage.objects.list` works out of the box with zero IAM Condition quirks; `main` applies remain fully state-locked (`default.tflock`) plus GitHub Actions `concurrency`.
* **Cost & FinOps**: Effectively `CHF 0.00 / month` (GCS bills per byte stored, not per bucket; KB-scale versioned state JSON in `EUROPE-WEST6` is `< CHF 0.001 / month`).
* **Security & Reliability**: 100% project self-contained (zero cross-project coupling or blast radius with `floralkaleidoskop`, `af-finanzen`, or `af-aidevs`); object versioning provides instant recovery from accidental state corruption; `roles/storage.objectUser` avoids the unnecessary IAM/retention rights of `roles/storage.objectAdmin`.
* **Pros & Cons**:
  * Good, because zero cross-project blast radius and matches Google Cloud's reference Zero-Trust architecture for GDG talks.
  * Good, because object versioning is enabled from Day 1 without mutating any shared legacy bucket.
  * Good, because `sa-gha-tf-plan` remains strictly read-only (`-lock=false`) and `sa-gha-tf-apply` uses minimal `roles/storage.objectUser`.
  * Bad / Trade-off, because departs from the single shared `af-terraform-states` bucket convention used in older projects.

##### Option 2.2: GCS Managed Folder (`gs://af-terraform-states/bibliothekarin/`) (REJECTED)
* **Description**: Create a GCS Managed Folder inside the shared `af-terraform-states` bucket and bind `objectViewer` / `objectUser` directly on the Managed Folder.
* **Data Engineering & Performance**: Authorizes `storage.objects.list` scoped to `prefix=bibliothekarin/`.
* **Cost & FinOps**: `CHF 0.00 / month`.
* **Security & Reliability**: Isolates objects from sibling folders, but keeps cross-project coupling to the host project of `af-terraform-states` and inherits `versioning_enabled: false`.
* **Pros & Cons**:
  * Good, because preserves the central `af-terraform-states` convention.
  * Bad / Trade-off, because cross-project dependency and missing state versioning unless mutating the shared bucket.

##### Option 2.3: Shared Bucket with Conditional Object IAM + Bucket-Level List-Only Custom Role (REJECTED)
* **Description**: Grant exact `==` object IAM Conditions on `af-terraform-states` plus a custom bucket role granting `storage.objects.list`.
* **Data Engineering & Performance**: Requires maintaining a custom IAM role in the host project.
* **Cost & FinOps**: `CHF 0.00 / month`.
* **Security & Reliability**: Leaks sibling project object names via bucket-wide `storage.objects.list` and maintains cross-project coupling.
* **Pros & Cons**:
  * Good, because avoids creating a new bucket.
  * Bad / Trade-off, because metadata leak across sibling projects and custom IAM role overhead.

#### Consequences
* **Positive**: Complete project self-containment (WIF + SAs + versioned state bucket all inside `bibliothekarin`), Day-1 state versioning, zero cross-project blast radius, and clean `objectViewer`/`objectUser` IAM.
* **Negative / Trade-offs**: One dedicated state bucket provisioned in `bibliothekarin` during one-time bootstrap (kept outside Terraform root state to avoid chicken-and-egg state deletion risk).
* **Confirmation**: Verified via `gcloud storage buckets describe gs://$TF_STATE_BUCKET` asserting `EUROPE-WEST6`, UBLA `true`, PAP `enforced`, versioning `true`, plus green `terraform init` + `plan -lock=false` under `sa-gha-tf-plan` and `apply` under `sa-gha-tf-apply`.

---

### Decision 3: Dual RO/RW Service Accounts & `gcp-apply` GitHub Environment Gate

#### Problem & Drivers
Terraform must both validate changes safely on PRs and execute real GCP API enablements (`google_project_service`) and future IAM/Service Account bindings on `main`. A single SA blurs read/write trust boundaries, whereas granting `roles/editor` or `roles/owner` violates Zero-Trust least privilege.

#### Considered Options

##### Option 3.1: Dual SAs (`sa-gha-tf-plan` RO + `sa-gha-tf-apply` Scoped Foundation Admin) + `gcp-apply` Environment (ACCEPTED)
* **Description**: Create two dedicated Service Accounts inside `bibliothekarin`:
  1. **`sa-gha-tf-plan@bibliothekarin.iam.gserviceaccount.com` (RO):** `roles/viewer` + `roles/iam.securityReviewer` on `bibliothekarin` (reads project resources, enabled APIs, and IAM policies for accurate `plan` diffs).
  2. **`sa-gha-tf-apply@bibliothekarin.iam.gserviceaccount.com` (RW):** `roles/viewer` + `roles/serviceusage.serviceUsageAdmin` (strict Story 1.1.2 least privilege — enables/manages GCP APIs only; zero unconditional `projectIamAdmin` or `serviceAccountAdmin` to prevent self-escalation to `owner`/`workloadIdentityPoolAdmin`). Workload-specific and delegated/conditioned IAM roles are added strictly in the future Epics that first provision those resources.
  Gate `terraform-apply` behind a GitHub Environment named **`gcp-apply`** configured with deployment branch policy restricted strictly to `main` (and capable of toggling optional manual reviewer approval anytime).
* **Data Engineering & Performance**: Enables immediate API activation and zero-friction IAM/SA creation across Epics 1–7 without manual `gcloud` role mutations on every PR.
* **Cost & FinOps**: `CHF 0.00 / month` (GCP IAM & GitHub Environments on public repos are free).
* **Security & Reliability**: Double-gated write path: GitHub Environment restricts deployment to `main`, AND GCP WIF cryptographically requires `attribute.repo_ref_env == 'arturroo/bibliothekarin:refs/heads/main:gcp-apply'` to impersonate `sa-gha-tf-apply`. Never grants `roles/owner`, `roles/editor`, or `roles/iam.workloadIdentityPoolAdmin`.
* **Pros & Cons**:
  * Good, because cleanly separates PR read-only validation from `main` write authority.
  * Good, because supports Terraform IAM bindings and API enablement cleanly while staying well short of `roles/owner`/`roles/editor`.
  * Bad / Trade-off, because workload-specific admin roles still need a tiny documented grant when introducing a new GCP service family (Firestore, Cloud Run, Budgets) for the first time.

##### Option 3.2: Minimal Story-1.1.2-Only Roles + Mandatory Manual Approval on Every Apply (REJECTED)
* **Description**: Grant `sa-gha-tf-apply` only `roles/serviceusage.serviceUsageAdmin` + `roles/viewer` initially and require manual GitHub Environment approval on every merge.
* **Data Engineering & Performance**: Adds manual pause and out-of-band `gcloud` step before nearly every Epic/Story.
* **Cost & FinOps**: `CHF 0.00 / month`.
* **Security & Reliability**: Marginally narrower initial IAM surface before Epic 2.
* **Pros & Cons**:
  * Good, because ultra-narrow day-1 role footprint.
  * Bad / Trade-off, because unnecessary operational friction when PR review already gates every merge to `main`.

##### Option 3.3: Broad `roles/editor` + `projectIamAdmin` Without Environment Gate (REJECTED)
* **Description**: Grant broad primitive `roles/editor` to `sa-gha-tf-apply` without a GitHub Environment.
* **Data Engineering & Performance**: Zero future role updates needed.
* **Cost & FinOps**: `CHF 0.00 / month`.
* **Security & Reliability**: Violates Zero-Trust least privilege (primitive role) and loses visual Environment deployment audit trail in GitHub Actions.
* **Pros & Cons**:
  * Good, because zero incremental role setup.
  * Bad / Trade-off, because unacceptable blast radius and poor GDG security posture.

#### Consequences
* **Positive**: Full Terraform API and IAM automation with strict RO/RW separation and dual enforcement (GitHub Environment + GCP WIF `refs/heads/main` condition).
* **Negative / Trade-offs**: Each new GCP service family added in future Epics documents its exact scoped role grant in that Story's ADR/PRD.
* **Confirmation**: Verified via `gcloud projects get-iam-policy bibliothekarin` asserting exact SA bindings and zero primitive roles (`roles/owner`, `roles/editor`).

---

### Decision 4: Dedicated Path-Filtered 3-Job DAG Workflow & Public-Repo Defense-in-Depth

#### Problem & Drivers
`arturroo/bibliothekarin` is a **public** repository (read-only for non-collaborators, but forks cannot be disabled on public GitHub repos and workflow logs are publicly visible). The Terraform workflow must isolate `id-token: write` from `ci-quality-and-security.yml`, render clearly as a DAG in GitHub's Workflow Visualization Graph, prevent external fork execution, mask infrastructure identifiers in public logs, and surface actionable diagnostics safely.

#### Considered Options

##### Option 4.1: Dedicated Path-Filtered 3-Job DAG (`.github/workflows/terraform.yml`) + Fresh `apply` + GitHub Secrets Masking (ACCEPTED)
* **Description**: Create `.github/workflows/terraform.yml` triggered on `pull_request` (targeting `main`), `push` (`main`), and `workflow_dispatch`, path-filtered to `terraform/**` and `.github/workflows/terraform.yml`. Wire three single-purpose jobs via `needs:` to render a clear DAG in GitHub Actions Visualization Graph:
  ```text
  [ static-checks (no GCP auth) ] ──▶ [ terraform-plan (RO SA) ] ──▶ [ terraform-apply (RW SA · env: gcp-apply · main only) ]
  ```
  - **`static-checks`** (`permissions: contents: read`): Runs `terraform fmt -check -recursive`, `terraform init -backend=false -lockfile=readonly`, and `terraform validate` with zero cloud credentials.
  - **`terraform-plan`** (`needs: [static-checks]`, `permissions: contents: read, id-token: write`, fork guard `github.event_name != 'pull_request' || github.event.pull_request.head.repo.full_name == github.repository`): Authenticates via WIF as `sa-gha-tf-plan`, runs `terraform init -lockfile=readonly -backend-config=...` and `terraform plan -lock=false -input=false`, and writes a concise non-sensitive summary to `$GITHUB_STEP_SUMMARY`.
  - **`terraform-apply`** (`needs: [terraform-plan]`, `if: github.event_name == 'push' && github.ref == 'refs/heads/main'`, `environment: gcp-apply`, `concurrency: { group: terraform-apply-bibliothekarin, cancel-in-progress: false }`, `permissions: contents: read, id-token: write`): Authenticates via WIF as `sa-gha-tf-apply`, runs `terraform apply -auto-approve -input=false`, and prints aggregated non-sensitive Terraform outputs to the job log and `$GITHUB_STEP_SUMMARY`.
  Store `$GCP_PROJECT_ID`, `$GCP_PROJECT_NUMBER`, `$TF_STATE_BUCKET`, `$TF_STATE_PREFIX`, `$GCP_WIF_PROVIDER`, `$GCP_TERRAFORM_SA_PLAN`, and `$GCP_TERRAFORM_SA_APPLY` (7 secrets) in **GitHub Actions Secrets (`secrets.*`)** so GitHub automatically masks (`***`) them in public logs and withholds them from forks (keeping non-sensitive `region = "europe-west6"` exclusively in `terraform/terraform.tfvars` so `default_region` renders cleanly in outputs). Enforce 4-layer public-repo protection: (1) GitHub Actions *"Require approval for all outside collaborators"*, (2) workflow repo-match guard (never `pull_request_target`), (3) cryptographic GCP WIF condition, (4) `main` branch ruleset.
* **Data Engineering & Performance**: Fast-fail syntax validation before OIDC auth; total PR DAG completes in `<= 2 min`; zero artifact upload/download latency.
* **Cost & FinOps**: Free on public GitHub repositories (`ubuntu-latest` minutes are free).
* **Security & Reliability**: Zero saved `tfplan` binary artifacts (which can embed sensitive attributes); `id-token: write` is never granted to `static-checks` or `ci-quality-and-security.yml`; actionable failure steps emit concise, non-secret diagnostic messages strictly on internal runs.
* **Pros & Cons**:
  * Good, because clean 3-stage DAG visual + Environment gate card in GitHub Actions UI.
  * Good, because avoids the security risk and plumbing of encrypted `tfplan` artifacts on a public repo.
  * Bad / Trade-off, because `terraform-apply` re-evaluates the plan at merge time rather than executing a saved plan binary (low risk because `concurrency` serializes all `main` applies and solo-owner PRs merge immediately after plan review).

##### Option 4.2: 4-Job DAG with Parallel Trivy + Encrypted `tfplan` Artifact Passing (REJECTED)
* **Description**: Duplicate Trivy scanning inside `terraform.yml`, save `tfplan` as an encrypted GitHub Actions artifact in `terraform-plan`, and decrypt/apply it in `terraform-apply`.
* **Data Engineering & Performance**: Extra encryption/upload/download steps and duplicated Trivy run (Trivy IaC scanning already runs in `ci-quality-and-security.yml`).
* **Cost & FinOps**: Free on public repo, higher maintenance overhead.
* **Security & Reliability**: Storing `tfplan` files as workflow artifacts on a public repo introduces unnecessary sensitive-state exposure risk if encryption or retention cleanup is misconfigured.
* **Pros & Cons**:
  * Good, because guarantees exact byte-for-byte plan-to-apply execution in large multi-team repos.
  * Bad / Trade-off, because over-engineered and introduces artifact-leak risk for a single-maintainer public repo.

##### Option 4.3: 2-Job DAG Collapsing Static Checks Into `terraform-plan` (REJECTED)
* **Description**: Run `fmt`, `validate`, and `plan` in one job, followed by `apply`.
* **Data Engineering & Performance**: Slightly fewer runner startups (~10s saved).
* **Cost & FinOps**: Free.
* **Security & Reliability**: Authenticates to GCP via OIDC even when HCL has basic syntax/formatting errors, and produces a less expressive DAG graph.
* **Pros & Cons**:
  * Good, because marginally shorter YAML.
  * Bad / Trade-off, because weaker privilege separation and flatter DAG visualization.

#### Consequences
* **Positive**: Clean visual 3-job DAG, strict OIDC isolation, zero sensitive artifacts, and hardened public-repo execution.
* **Negative / Trade-offs**: Requires configuring the 7 GitHub Actions Secrets, `gcp-apply` Environment, fork approval policy, and `main` branch ruleset once during bootstrap.
* **Confirmation**: Verified via live PR DAG run (`static-checks` ✓ → `terraform-plan` ✓, `terraform-apply` skipped), live `main` merge DAG run (all 3 stages ✓ with non-sensitive outputs printed and secrets redacted as `***`), and existing `ci-quality-and-security.yml` remaining green.

---

### Decision 5: Lean Modular Terraform Layout, Non-Sensitive Output Contract & `linux_amd64`-Only `.terraform.lock.hcl`

#### Problem & Drivers
Legacy repos accumulated 800–1,400 line `variables.tf` files mixing schema and hardcoded defaults. Meanwhile, Terraform runs exclusively on `linux_amd64` (GitHub Actions `ubuntu-latest` and local Linux environments), so provider checksum pinning should enforce strict cryptographic verification without widening platform binary surface unnecessarily.

#### Considered Options

##### Option 5.1: Schema-Only `variables.tf` + `terraform.tfvars` / Domain `*.auto.tfvars` + Module `outputs.tf` Contract + `linux_amd64`-Only `.terraform.lock.hcl` (ACCEPTED)
* **Description**:
  - Keep `terraform/variables.tf` strictly to lean type definitions, descriptions, and validations (zero giant hardcoded maps).
  - Place non-sensitive baseline configuration (e.g., `enabled_apis`, default `region`) in `terraform/terraform.tfvars`; future Epics add domain-split `*.auto.tfvars` (e.g., `firestore.auto.tfvars`, `cloud_run.auto.tfvars`) and reusable modules under `terraform/modules/*`. Pass `project_id` via `TF_VAR_project_id` from GitHub Secrets.
  - Establish a repository-wide output contract: every future module in `terraform/modules/*` exposes essential non-sensitive outputs in `outputs.tf`, aggregated by root `terraform/outputs.tf` and printed at the end of `terraform apply` (never secrets; any sensitive output marked `sensitive = true`). Root `outputs.tf` outputs non-sensitive foundation facts (default region, enabled APIs count/list; keep masked `project_id`/`project_number` omitted from public summary or marked `sensitive = true` so GitHub log redaction stays clean).
  - Generate and commit `terraform/.terraform.lock.hcl` with cryptographic SHA-256 hashes strictly for **`linux_amd64`** (`terraform providers lock -platform=linux_amd64`) and enforce `terraform init -lockfile=readonly` in CI.
* **Data Engineering & Performance**: Deterministic `hashicorp/google ~> 7.0` provider resolution across GitHub Actions (`ubuntu-latest`) and local `linux_amd64` environments with zero surprise minor-version drift.
* **Cost & FinOps**: `CHF 0.00 / month`.
* **Security & Reliability**: Minimizes the pinned binary surface strictly to `linux_amd64` while `-lockfile=readonly` cryptographically verifies provider checksums against committed hashes (supply-chain defense). Clean separation of schema, values, and secrets prevents accidental secret commits.
* **Pros & Cons**:
  * Good, because eliminates monolithic `variables.tf` sprawl and enforces consistent module outputs from Day 1.
  * Good, because minimizes platform surface strictly to `linux_amd64` while keeping the lockfile lean.
  * Bad / Trade-off, because running Terraform natively on Windows/macOS later would require adding that platform's hash to `.terraform.lock.hcl` first.

##### Option 5.2: Dual-Platform (`linux_amd64` + `windows_amd64`) `.terraform.lock.hcl` (REJECTED)
* **Description**: Commit provider hashes for both `linux_amd64` and `windows_amd64`.
* **Data Engineering & Performance**: Identical on `linux_amd64`.
* **Cost & FinOps**: Identical.
* **Security & Reliability**: Adds unused Windows binary hashes to the lockfile despite Terraform never running natively on Windows.
* **Pros & Cons**:
  * Good, because supports native Windows PowerShell out of the box if ever installed.
  * Bad / Trade-off, because unnecessary platform surface when all execution is `linux_amd64`.

##### Option 5.3: Omit `.terraform.lock.hcl` (REJECTED)
* **Description**: Gitignore `.terraform.lock.hcl` and rely only on `~> 7.0` constraint.
* **Data Engineering & Performance**: Silently pulls newer `7.x` patch/minor releases on every CI run.
* **Cost & FinOps**: Identical.
* **Security & Reliability**: Disables Terraform provider checksum verification and allows non-deterministic provider behavior in CI.
* **Pros & Cons**:
  * Good, because zero lockfile maintenance.
  * Bad / Trade-off, because unacceptable supply-chain and reproducibility regression.

#### Consequences
* **Positive**: Clean, maintainable root Terraform layout, consistent module output visibility, and minimal `linux_amd64`-only cryptographically pinned provider downloads.
* **Negative / Trade-offs**: Lockfile updates are explicit PR changes whenever bumping `hashicorp/google` (or if another OS architecture is ever intentionally adopted).
* **Confirmation**: Verified via `terraform init -backend=false -lockfile=readonly` passing in `static-checks` and `terraform init -lockfile=readonly` passing in `terraform-plan` and `terraform-apply`.

---

## 4. Technical Baseline Divergence (`GEMINI.md`)

None — 100% adherence to [GEMINI.md](../../GEMINI.md) and [docs/ADR-000-system-architecture.md](../../docs/ADR-000-system-architecture.md).

---

## 5. More Information

* **Related Documents**:
  - [BRD.md](BRD.md)
  - [docs/ADR-000-system-architecture.md](../../docs/ADR-000-system-architecture.md)
  - [ROADMAP.md](../../ROADMAP.md)
  - [BACKLOG.md](../../BACKLOG.md)
  - [GEMINI.md](../../GEMINI.md)
* **Scoped Context Recommendation (For Implementation Phase)**: When `terraform/` is created in Story 1.1.2, add a concise scoped `terraform/GEMINI.md` (~20 lines) capturing the two reusable conventions locked here — (1) every `terraform/modules/*` exposes non-sensitive `outputs.tf` aggregated by root `outputs.tf`, and (2) `.terraform.lock.hcl` pins `linux_amd64` only with `-lockfile=readonly` in CI — keeping root [GEMINI.md](../../GEMINI.md) lean (`< 16 KB`).
