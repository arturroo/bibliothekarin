# Terraform (`terraform/`) — Scoped Engineering Conventions

- **Provider & CLI:** Terraform `>= 1.14.0, < 2.0.0` (CI pinned to `1.14.3`), `hashicorp/google ~> 7.0`, ADC / WIF OIDC authentication only (zero `credentials = file(...)` blocks or static SA JSON keys). On Windows (`ARTSPACE9`), run `terraform` via **WSL** from `~/git/arturroo/bibliothekarin` (`wsl bash -lc "cd ~/git/arturroo/bibliothekarin && terraform ..."`), and run `gcloud` directly from PowerShell (`PATH`).
- **Backend Parameterization:** Keep `backend "gcs" {}` empty in `backend.tf`; inject `-backend-config="bucket=..."` and `-backend-config="prefix=..."` from masked GitHub Secrets at `terraform init`.
- **Lean Variable Layout:** Keep `variables.tf` strictly to type definitions, descriptions, and validations. Place non-sensitive config in `terraform.tfvars` and domain-split `*.auto.tfvars` (e.g., `firestore.auto.tfvars`, `cloud_run.auto.tfvars`). Never put secrets in `.tfvars`.
- **Module Output Contract:** Every module under `terraform/modules/*` must expose essential non-sensitive outputs in its own `outputs.tf`. Aggregate them in root `terraform/outputs.tf`; mark sensitive outputs with `sensitive = true` so `terraform-apply` filters them out cleanly.
- **Provider Lockfile:** `.terraform.lock.hcl` pins `linux_amd64` only. CI enforces `terraform init -lockfile=readonly`. When intentionally upgrading `hashicorp/google`, run `terraform -chdir=terraform providers lock -platform=linux_amd64`.
- **API Safety:** `google_project_service` resources must set `disable_on_destroy = false` and `disable_dependent_services = false`.
- **Container Builds:** Never run `gcloud builds submit` inside Terraform `local-exec`. Build and push images in GitHub Actions CI and pass immutable digests into Terraform.
- **Archive Exclusions:** Every `archive_file` packaging source code must include `excludes = [".git", ".venv", "__pycache__", ".pytest_cache", ".zips", "zips", ".gemini", "node_modules", ".DS_Store"]`.
