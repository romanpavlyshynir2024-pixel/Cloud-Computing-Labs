variable "cache_enabled" {
  type    = bool
  default = true
}
resource "aws_appautoscaling_target" "api" {
  max_capacity       = 4
  min_capacity       = 1
  resource_id        = "service/${aws_ecs_cluster.api.name}/${aws_ecs_service.api.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}
resource "aws_appautoscaling_policy" "cpu" {
  name               = "flightlab-cpu"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.api.resource_id
  scalable_dimension = aws_appautoscaling_target.api.scalable_dimension
  service_namespace  = "ecs"
  target_tracking_scaling_policy_configuration {
    target_value       = 60
    scale_out_cooldown = 60
    scale_in_cooldown  = 180
    predefined_metric_specification { predefined_metric_type = "ECSServiceAverageCPUUtilization" }
  }
}
resource "aws_cloudwatch_metric_alarm" "cpu" {
  alarm_name          = "flightlab-overload"
  namespace           = "AWS/ECS"
  metric_name         = "CPUUtilization"
  statistic           = "Average"
  dimensions          = { ClusterName = aws_ecs_cluster.api.name, ServiceName = aws_ecs_service.api.name }
  period              = 60
  evaluation_periods  = 2
  threshold           = 70
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}
locals {
  dims = ["ClusterName", aws_ecs_cluster.api.name, "ServiceName", aws_ecs_service.api.name]
}
resource "aws_cloudwatch_dashboard" "scale" {
  dashboard_name = "FlightLabScale"
  dashboard_body = jsonencode({ widgets = [for i, w in [
    { title = "Tasks", stat = "Average", metrics = [for m in ["DesiredTaskCount", "RunningTaskCount"] : concat(["ECS/ContainerInsights", m], local.dims)] },
    { title = "CPU %", stat = "Average", metrics = [concat(["AWS/ECS", "CPUUtilization"], local.dims)] },
    { title = "Requests/min", stat = "Sum", metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", local.alb]] },
    { title = "p95 seconds", stat = "p95", metrics = [["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", local.alb]] },
    { title = "5xx", stat = "Sum", metrics = [for m in ["HTTPCode_Target_5XX_Count", "HTTPCode_ELB_5XX_Count"] : ["AWS/ApplicationELB", m, "LoadBalancer", local.alb]] }
  ] : { type = "metric", x = 0, y = i * 5, width = 24, height = 5, properties = merge(w, { region = "eu-central-1", period = 60 }) }] })
}
resource "aws_apigatewayv2_api" "load" {
  name          = "flightlab-load-https"
  protocol_type = "HTTP"
}
resource "aws_apigatewayv2_integration" "load" {
  api_id                 = aws_apigatewayv2_api.load.id
  integration_type       = "HTTP_PROXY"
  integration_method     = "ANY"
  integration_uri        = "http://${aws_lb.web.dns_name}"
  request_parameters     = { "overwrite:path" = "$request.path" }
  payload_format_version = "1.0"
}
resource "aws_apigatewayv2_route" "load" {
  api_id    = aws_apigatewayv2_api.load.id
  route_key = "ANY /{proxy+}"
  target    = "integrations/${aws_apigatewayv2_integration.load.id}"
}
resource "aws_apigatewayv2_stage" "load" {
  api_id      = aws_apigatewayv2_api.load.id
  name        = "$default"
  auto_deploy = true
}
output "load_url" { value = aws_apigatewayv2_api.load.api_endpoint }
