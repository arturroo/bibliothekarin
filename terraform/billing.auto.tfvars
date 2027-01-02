billing_budget_display_name = "bibliothekarin-monthly-budget-chf"
billing_budget_currency     = "CHF"
billing_budget_amount_units = "25"
billing_budget_credit_types = "INCLUDE_ALL_CREDITS"

# Monthly financial circuit breakers matching docs/ADR-000-system-architecture.md:
# 20% = CHF 5, 60% = CHF 15, 100% = CHF 25 (plus 100% forecasted early warning).
billing_budget_thresholds = [
  {
    threshold_percent = 0.2
    spend_basis       = "CURRENT_SPEND"
  },
  {
    threshold_percent = 0.6
    spend_basis       = "CURRENT_SPEND"
  },
  {
    threshold_percent = 1.0
    spend_basis       = "CURRENT_SPEND"
  },
  {
    threshold_percent = 1.0
    spend_basis       = "FORECASTED_SPEND"
  },
]
