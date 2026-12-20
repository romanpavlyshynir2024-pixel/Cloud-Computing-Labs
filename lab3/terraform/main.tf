terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.6" }
    random  = { source = "hashicorp/random", version = "~> 3.7" }
  }
}
provider "aws" { region = "eu-central-1" }
resource "random_password" "key" {
  length  = 40
  special = false
}
resource "aws_sqs_queue" "dead" {
  name                      = "iot-dead"
  message_retention_seconds = 1209600
}
resource "aws_sqs_queue" "events" {
  name                       = "iot-events"
  visibility_timeout_seconds = 180
  redrive_policy             = jsonencode({ deadLetterTargetArn = aws_sqs_queue.dead.arn, maxReceiveCount = 3 })
}
resource "aws_vpc" "db" {
  cidr_block           = "10.55.0.0/16"
  enable_dns_hostnames = true
}
data "aws_availability_zones" "all" { state = "available" }
resource "aws_subnet" "db" {
  count             = 3
  vpc_id            = aws_vpc.db.id
  availability_zone = data.aws_availability_zones.all.names[count.index]
  cidr_block        = cidrsubnet(aws_vpc.db.cidr_block, 8, count.index)
}
resource "aws_db_subnet_group" "db" { subnet_ids = aws_subnet.db[*].id }
resource "aws_rds_cluster" "iot" {
  cluster_identifier          = "flightlab-iot"
  engine                      = "aurora-postgresql"
  engine_version              = "16"
  master_username             = "iotadmin"
  manage_master_user_password = true
  database_name               = "iot"
  storage_encrypted           = true
  db_subnet_group_name        = aws_db_subnet_group.db.name
  enable_http_endpoint        = true
  skip_final_snapshot         = true
  serverlessv2_scaling_configuration {
    min_capacity = 0.5
    max_capacity = 2
  }
}
resource "aws_rds_cluster_instance" "writer" {
  cluster_identifier  = aws_rds_cluster.iot.id
  engine              = aws_rds_cluster.iot.engine
  instance_class      = "db.serverless"
  publicly_accessible = false
}
data "archive_file" "lambda" {
  type        = "zip"
  source_file = "../functions/api.py"
  output_path = "api.zip"
}
locals {
  secret = aws_rds_cluster.iot.master_user_secret[0].secret_arn
  routes = { "POST /measurements" = "ingest", "GET /sensors/{sensor_id}/history" = "history" }
}
resource "aws_iam_role" "fn" {
  for_each           = toset(["ingest", "history", "process"])
  name               = "flightlab-iot-${each.key}"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }] })
}
resource "aws_cloudwatch_log_group" "fn" {
  for_each          = aws_iam_role.fn
  name              = "/aws/lambda/${each.value.name}"
  retention_in_days = 7
}
resource "aws_iam_role_policy" "fn" {
  for_each = aws_iam_role.fn
  role     = each.value.id
  policy = jsonencode({ Version = "2012-10-17", Statement = concat(
    [{ Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.fn[each.key].arn}:*" }],
    each.key == "history" ? [] : [{ Effect = "Allow", Action = each.key == "ingest" ? tolist(["sqs:SendMessage"]) : tolist(["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]), Resource = aws_sqs_queue.events.arn }],
    each.key == "ingest" ? [] : [{ Effect = "Allow", Action = "rds-data:ExecuteStatement", Resource = aws_rds_cluster.iot.arn }, { Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = local.secret }]
  ) })
}
resource "aws_lambda_function" "fn" {
  for_each         = aws_iam_role.fn
  function_name    = each.value.name
  role             = each.value.arn
  runtime          = "python3.12"
  handler          = each.key == "process" ? "api.process" : "api.http"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  timeout          = 25
  memory_size      = 512
  environment {
    variables = { KEY = each.key == "process" ? "" : random_password.key.result, QUEUE = aws_sqs_queue.events.url, DB = aws_rds_cluster.iot.arn, SECRET = local.secret }
  }
  depends_on = [aws_iam_role_policy.fn, aws_rds_cluster_instance.writer]
}
resource "aws_lambda_event_source_mapping" "events" {
  event_source_arn        = aws_sqs_queue.events.arn
  function_name           = aws_lambda_function.fn["process"].arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"]
  scaling_config { maximum_concurrency = 5 }
}
resource "aws_apigatewayv2_api" "api" {
  name          = "iot"
  protocol_type = "HTTP"
}
resource "aws_apigatewayv2_stage" "live" {
  api_id      = aws_apigatewayv2_api.api.id
  name        = "$default"
  auto_deploy = true
}
resource "aws_apigatewayv2_integration" "fn" {
  for_each               = local.routes
  api_id                 = aws_apigatewayv2_api.api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.fn[each.value].invoke_arn
  payload_format_version = "2.0"
}
resource "aws_apigatewayv2_route" "fn" {
  for_each  = local.routes
  api_id    = aws_apigatewayv2_api.api.id
  route_key = each.key
  target    = "integrations/${aws_apigatewayv2_integration.fn[each.key].id}"
}
resource "aws_lambda_permission" "api" {
  for_each      = local.routes
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn[each.value].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.api.execution_arn}/*/*"
}
output "url" { value = aws_apigatewayv2_api.api.api_endpoint }
output "key" {
  value     = random_password.key.result
  sensitive = true
}
output "queue" { value = aws_sqs_queue.events.url }
output "dead" { value = aws_sqs_queue.dead.url }
