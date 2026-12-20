resource "aws_sns_topic" "alerts" {
  depends_on = [aws_budgets_budget.first]
  name       = "flightlab-alerts"
}
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.email
}
locals {
  alb = aws_lb.web.arn_suffix
  tg  = aws_lb_target_group.api.arn_suffix
  charts = [
    ["AWS/ApplicationELB", "RequestCount", "Sum"],
    ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "Sum"],
    ["AWS/ApplicationELB", "TargetResponseTime", "Average"],
    ["AWS/ECS", "CPUUtilization", "Average"],
    ["AWS/ECS", "MemoryUtilization", "Average"],
    ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "Sum"]
  ]
}
resource "aws_cloudwatch_dashboard" "api" {
  dashboard_name = "FlightLab"
  dashboard_body = jsonencode({ widgets = [for i, m in local.charts : {
    type = "metric", x = (i % 2) * 12, y = floor(i / 2) * 6, width = 12, height = 6,
    properties = { region = "eu-central-1", title = m[1], stat = m[2], period = 60,
      metrics = [concat(slice(m, 0, 2), m[0] == "AWS/ECS" ? tolist(["ClusterName", aws_ecs_cluster.api.name, "ServiceName", aws_ecs_service.api.name]) : tolist(["LoadBalancer", local.alb]))]
    }
  }] })
}
resource "aws_cloudwatch_metric_alarm" "health" {
  alarm_name          = "flightlab-no-healthy-targets"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HealthyHostCount"
  dimensions          = { LoadBalancer = local.alb, TargetGroup = local.tg }
  statistic           = "Minimum"
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  period              = 60
  evaluation_periods  = 2
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
