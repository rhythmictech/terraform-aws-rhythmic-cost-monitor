locals {
  scope_to_linked_accounts = length(var.monitored_linked_account_ids) > 0
}

# AWS services monitor: evaluates each service across every linked account and
# cannot be filtered, so it is only used when no account scope is set
resource "aws_ce_anomaly_monitor" "cost_alerts" {
  count = local.scope_to_linked_accounts ? 0 : 1

  name              = var.anomaly_cost_monitor_name
  monitor_dimension = "SERVICE"
  monitor_type      = "DIMENSIONAL"
  tags              = local.tags
}

moved {
  from = aws_ce_anomaly_monitor.cost_alerts
  to   = aws_ce_anomaly_monitor.cost_alerts[0]
}

# One customer managed monitor per account, so each account's spend is
# evaluated on its own. A single monitor would aggregate its accounts (max 10).
resource "aws_ce_anomaly_monitor" "linked_account" {
  for_each = toset(var.monitored_linked_account_ids)

  name         = "${var.anomaly_cost_monitor_name}-${each.key}"
  monitor_type = "CUSTOM"
  tags         = local.tags

  # the unused keys are set to null to match what the provider reads back
  monitor_specification = jsonencode({
    And            = null
    CostCategories = null
    Not            = null
    Or             = null
    Tags           = null

    Dimensions = {
      Key          = "LINKED_ACCOUNT"
      MatchOptions = null
      Values       = [each.key]
    }
  })
}

resource "aws_ce_anomaly_subscription" "cost_alerts" {
  name      = var.anomaly_cost_subscription_name
  frequency = "IMMEDIATE"
  monitor_arn_list = concat(
    aws_ce_anomaly_monitor.cost_alerts[*].arn,
    values(aws_ce_anomaly_monitor.linked_account)[*].arn
  )
  tags = local.tags

  threshold_expression {
    and {
      dimension {
        key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
        match_options = ["GREATER_THAN_OR_EQUAL"]
        values        = [var.anomaly_total_impact_absolute_threshold]
      }
    }
    and {
      dimension {
        key           = "ANOMALY_TOTAL_IMPACT_PERCENTAGE"
        match_options = ["GREATER_THAN_OR_EQUAL"]
        values        = [var.anomaly_total_impact_percentage_threshold]
      }
    }
  }

  subscriber {
    type    = "SNS"
    address = aws_sns_topic.cost_alerts.arn
  }

  depends_on = [aws_sns_topic_policy.cost_alerts]
}
