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
