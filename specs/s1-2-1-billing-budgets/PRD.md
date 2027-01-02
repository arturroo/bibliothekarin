---
author: Artur Fejklowicz
copyright: "Copyright (c) 2026 Artur Fejklowicz"
license: Apache-2.0
status: Accepted
version: 1.0.0
story: 1.2.1
created_at: 2027-01-02
updated_at: 2027-01-02
---

# PRD — Story 1.2.1: Terraform GCP Billing Budget Alerts (`CHF 5 / 15 / 25`) & Core Monitoring

**Parent Traceability:**
- Backlog: [BACKLOG.md](../../BACKLOG.md) — Epic 1, Feature 1.2, Story 1.2.1
- Parent Architecture: [docs/ADR-000-system-architecture.md](../../docs/ADR-000-system-architecture.md) — Decision 3 (Financial Circuit Breakers)
- Scoped Terraform Standards: [terraform/GEMINI.md](../../terraform/GEMINI.md)

---

## 1. Purpose

Provision IaC-managed monthly GCP billing budget alerts (**CHF 5 / CHF 15 / CHF 25** actual spend plus **100% forecasted** early warning) and a dedicated email Cloud Monitoring notification channel **before** deploying any Vertex AI Gemini Live or Vision workloads.

Keeping billing account ID and alert email strictly inside GitHub Actions Secrets (`TF_VAR_*`) ensures zero PII or billing identifiers are committed to Git or leaked in public CI summaries.

## 2. In Scope

- Enable `billingbudgets.googleapis.com` in `terraform/terraform.tfvars` (`monitoring.googleapis.com` is already enabled).
- Add an aliased `google.billing` provider (`user_project_override = true`, `billing_project = var.project_id`) in `terraform/providers.tf` so Cloud Billing Budget API calls always bill quota against the target project cleanly under both WIF service accounts and local ADCs.
- Create `google_monitoring_notification_channel.billing_email` (type `email`) using sensitive `var.billing_alert_email`.
- Create `google_billing_budget.monthly` scoped strictly to the target project (`projects/${data.google_project.current.number}`), monthly calendar period, `CHF 25` budget cap, and thresholds:
  - `0.2` (`CURRENT_SPEND`) — **CHF 5**
  - `0.6` (`CURRENT_SPEND`) — **CHF 15**
  - `1.0` (`CURRENT_SPEND`) — **CHF 25**
  - `1.0` (`FORECASTED_SPEND`) — **CHF 25 projected**
- Route notifications exclusively through the Terraform-managed email channel (`disable_default_iam_recipients = true`) to prevent duplicate/untracked recipient emails.
- Place non-sensitive budget configuration in `terraform/billing.auto.tfvars` and strict type/validation schemas in `terraform/variables.tf`.
- Expose non-sensitive budget summary outputs and mark resource IDs containing the billing account ID or project number as `sensitive = true` in `terraform/outputs.tf`.
- Wire `TF_VAR_billing_account_id` and `TF_VAR_billing_alert_email` from GitHub Secrets in `.github/workflows/terraform.yml` with actionable missing-secret and IAM error messages.

## 3. Out of Scope (Deferred)

- **Cloud Run `5xx` and latency alerting policies:** Intentionally deferred until `cr-lydia-agent` is deployed in **Story 3.2.1** (reusing `google_monitoring_notification_channel.billing_email`), avoiding empty/no-op alerting policies before the service exists.
- **Automated budget-driven kill switch (Pub/Sub → unlink billing):** Out of scope for this story; alerts are notification-only financial circuit breakers.

## 4. One-Time Manual Prerequisites (Before Merge / Apply)

1. **GitHub Actions Repository Secrets** (`Settings -> Secrets and variables -> Actions`):
   - `GCP_BILLING_ACCOUNT_ID` — format `XXXXXX-XXXXXX-XXXXXX` (from `gcloud billing accounts list`).
   - `GCP_BILLING_ALERT_EMAIL` — recipient email for budget alerts.
2. **Billing Account IAM (Zero-Trust, least privilege):**
   - `sa-gha-tf-plan@<project>.iam.gserviceaccount.com` → `roles/billing.viewer` on the billing account.
   - `sa-gha-tf-apply@<project>.iam.gserviceaccount.com` → `roles/billing.costsManager` on the billing account.
3. **Project IAM (Zero-Trust, least privilege):**
   - `sa-gha-tf-plan@<project>.iam.gserviceaccount.com` → `roles/serviceusage.serviceUsageConsumer` on the target project (required for `user_project_override = true` quota-project checks; `roles/viewer` already covers reading notification channels).
   - `sa-gha-tf-apply@<project>.iam.gserviceaccount.com` → `roles/monitoring.notificationChannelEditor` on the target project (`roles/serviceusage.serviceUsageAdmin` already covers `user_project_override = true`).
4. **Currency Alignment:** Verify the target GCP billing account currency is `CHF` (Cloud Billing Budgets API requires `currency_code` to match the billing account currency).

## 5. Verification & Acceptance Criteria

- `terraform -chdir=terraform fmt -check -recursive -diff` passes with zero formatting diffs.
- `terraform -chdir=terraform init -backend=false -input=false -lockfile=readonly -no-color` and `terraform -chdir=terraform validate -no-color` pass locally and in CI.
- PR CI `terraform-plan` succeeds via WIF and shows planned additions for `billingbudgets.googleapis.com`, the email notification channel, and the monthly `CHF 25` budget with zero leaked secrets/PII.
- Merge to `main` runs `terraform-apply` cleanly, publishing non-sensitive outputs only.
- Note: Verify Google's email confirmation flow if required for the Monitoring notification channel after first apply.
