data "google_project" "current" {
  project_id = var.project_id
}

resource "google_project_service" "enabled" {
  for_each = var.enabled_apis

  project                    = data.google_project.current.project_id
  service                    = each.value
  disable_on_destroy         = false
  disable_dependent_services = false
}
