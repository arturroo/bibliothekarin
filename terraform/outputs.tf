output "default_region" {
  description = "Default GCP region configured for baseline infrastructure."
  value       = var.region
}

output "enabled_apis" {
  description = "Sorted list of Google Cloud APIs declaratively enabled on the target project."
  value       = sort([for s in google_project_service.enabled : s.service])
}

output "enabled_apis_count" {
  description = "Total number of Google Cloud APIs declaratively enabled on the target project."
  value       = length(google_project_service.enabled)
}

output "project_id" {
  description = "Target GCP project ID (marked sensitive to keep public CI summaries redacted)."
  value       = data.google_project.current.project_id
  sensitive   = true
}

output "project_number" {
  description = "Target GCP project number (marked sensitive to keep public CI summaries redacted)."
  value       = data.google_project.current.number
  sensitive   = true
}

output "billing_budget_display_name" {
  description = "Display name of the monthly GCP billing budget."
  value       = google_billing_budget.monthly.display_name
}

output "billing_budget_limit" {
  description = "Configured monthly billing budget cap with ISO 4217 currency code."
  value       = "${var.billing_budget_amount_units} ${var.billing_budget_currency}"
}

output "billing_budget_threshold_count" {
  description = "Number of alert threshold rules configured on the monthly billing budget."
  value       = length(var.billing_budget_thresholds)
}

output "billing_budget_id" {
  description = "Full resource ID of the monthly GCP billing budget (sensitive because it embeds the billing account ID)."
  value       = google_billing_budget.monthly.id
  sensitive   = true
}

output "billing_notification_channel_name" {
  description = "Full resource name of the Cloud Monitoring email channel (sensitive because it embeds the project number)."
  value       = google_monitoring_notification_channel.billing_email.name
  sensitive   = true
}
