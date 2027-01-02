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

variable "billing_account_id" {
  description = "GCP Billing Account ID (XXXXXX-XXXXXX-XXXXXX) supplied via TF_VAR_billing_account_id from masked GitHub Secrets or local shell."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[0-9A-F]{6}-[0-9A-F]{6}-[0-9A-F]{6}$", var.billing_account_id))
    error_message = "billing_account_id must match XXXXXX-XXXXXX-XXXXXX (uppercase hexadecimal, e.g. from 'gcloud billing accounts list')."
  }
}

variable "billing_alert_email" {
  description = "Recipient email address for Cloud Monitoring billing budget alerts (supplied via TF_VAR_billing_alert_email from masked GitHub Secrets or local shell)."
  type        = string
  sensitive   = true

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.billing_alert_email))
    error_message = "billing_alert_email must be a valid email address with no whitespace."
  }
}

variable "billing_budget_display_name" {
  description = "Display name of the monthly GCP billing budget."
  type        = string

  validation {
    condition     = length(trimspace(var.billing_budget_display_name)) > 0
    error_message = "billing_budget_display_name must be non-empty."
  }
}

variable "billing_budget_currency" {
  description = "ISO 4217 3-letter currency code matching the GCP billing account currency (for example, CHF)."
  type        = string

  validation {
    condition     = can(regex("^[A-Z]{3}$", var.billing_budget_currency))
    error_message = "billing_budget_currency must be an uppercase 3-letter ISO 4217 currency code (e.g. CHF)."
  }
}

variable "billing_budget_amount_units" {
  description = "Whole-unit monthly budget cap as a string (protobuf Money.units, for example, \"25\")."
  type        = string

  validation {
    condition     = can(regex("^[1-9][0-9]*$", var.billing_budget_amount_units))
    error_message = "billing_budget_amount_units must be a positive integer string without leading zeros (e.g. \"25\")."
  }
}

variable "billing_budget_credit_types" {
  description = "How GCP credits are treated when evaluating billing budget spend."
  type        = string

  validation {
    condition     = contains(["INCLUDE_ALL_CREDITS", "EXCLUDE_ALL_CREDITS", "INCLUDE_SPECIFIED_CREDITS"], var.billing_budget_credit_types)
    error_message = "billing_budget_credit_types must be one of INCLUDE_ALL_CREDITS, EXCLUDE_ALL_CREDITS, or INCLUDE_SPECIFIED_CREDITS."
  }
}

variable "billing_budget_thresholds" {
  description = "List of billing budget alert threshold rules (percentage of cap and spend basis)."
  type = list(object({
    threshold_percent = number
    spend_basis       = string
  }))

  validation {
    condition = (
      length(var.billing_budget_thresholds) > 0 &&
      alltrue([
        for rule in var.billing_budget_thresholds :
        rule.threshold_percent > 0 &&
        rule.threshold_percent <= 10 &&
        contains(["CURRENT_SPEND", "FORECASTED_SPEND"], rule.spend_basis)
      ])
    )
    error_message = "billing_budget_thresholds must be non-empty, with threshold_percent in (0, 10] and spend_basis in [CURRENT_SPEND, FORECASTED_SPEND]."
  }
}
