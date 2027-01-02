variable "project_id" {
  description = "Target GCP project ID (supplied via TF_VAR_project_id from masked GitHub Secrets or local shell)."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.project_id))
    error_message = "project_id must be a valid lowercase GCP project ID (6-30 chars, letters/digits/hyphens, starting with a letter and ending with a letter or digit)."
  }
}

variable "region" {
  description = "Default GCP region for baseline regional resources."
  type        = string

  validation {
    condition     = can(regex("^[a-z]+-[a-z]+[0-9]+$", var.region))
    error_message = "region must be a valid GCP region identifier (for example, europe-west6)."
  }
}

variable "enabled_apis" {
  description = "Set of Google Cloud APIs declaratively enabled on the target project (disable_on_destroy = false)."
  type        = set(string)

  validation {
    condition     = length(var.enabled_apis) > 0 && alltrue([for api in var.enabled_apis : can(regex("^[a-z0-9-]+\\.googleapis\\.com$", api))])
    error_message = "enabled_apis must be non-empty and every entry must match ^[a-z0-9-]+\\.googleapis\\.com$."
  }
}
