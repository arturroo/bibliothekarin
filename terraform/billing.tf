resource "google_monitoring_notification_channel" "billing_email" {
  project      = data.google_project.current.project_id
  display_name = "Billing Budget Alerts (Email)"
  type         = "email"

  labels = {
    email_address = var.billing_alert_email
  }

  depends_on = [google_project_service.enabled]
}

resource "google_billing_budget" "monthly" {
  provider = google.billing

  billing_account = var.billing_account_id
  display_name    = var.billing_budget_display_name

  budget_filter {
    projects               = ["projects/${data.google_project.current.number}"]
    calendar_period        = "MONTH"
    credit_types_treatment = var.billing_budget_credit_types
  }

  amount {
    specified_amount {
      currency_code = var.billing_budget_currency
      units         = var.billing_budget_amount_units
    }
  }

  dynamic "threshold_rules" {
    for_each = var.billing_budget_thresholds

    content {
      threshold_percent = threshold_rules.value.threshold_percent
      spend_basis       = threshold_rules.value.spend_basis
    }
  }

  all_updates_rule {
    monitoring_notification_channels = [google_monitoring_notification_channel.billing_email.name]
    disable_default_iam_recipients   = true
    schema_version                   = "1.0"
  }

  depends_on = [google_project_service.enabled]
}
