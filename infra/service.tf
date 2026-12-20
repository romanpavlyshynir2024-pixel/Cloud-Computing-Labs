resource "aws_db_subnet_group" "db" {
  name       = "flightlab"
  subnet_ids = local.isolated
}
resource "random_password" "secret" {
  for_each   = toset(["DB_PASSWORD", "JWT_KEY"])
  length     = 48
  special    = false
  depends_on = [aws_budgets_budget.first]
}
resource "aws_ssm_parameter" "secret" {
  for_each = random_password.secret
  name     = "/flightlab/${each.key}"
  type     = "SecureString"
  value    = each.value.result
}
resource "aws_db_instance" "db" {
  identifier               = "flightlab"
  engine                   = "postgres"
  engine_version           = "16"
  instance_class           = "db.t4g.micro"
  allocated_storage        = 20
  storage_type             = "gp3"
  storage_encrypted        = true
  db_name                  = "flights"
  username                 = "flightadmin"
  password                 = random_password.secret["DB_PASSWORD"].result
  db_subnet_group_name     = aws_db_subnet_group.db.name
  vpc_security_group_ids   = [aws_security_group.sg["db"].id]
  publicly_accessible      = false
  backup_retention_period  = 0
  skip_final_snapshot      = true
  delete_automated_backups = true
}
resource "aws_ecr_repository" "api" {
  depends_on   = [aws_budgets_budget.first]
  name         = "flightlab"
  force_delete = true
}
resource "terraform_data" "build" {
  triggers_replace = [aws_ecr_repository.api.repository_url]
  provisioner "local-exec" {
    working_dir = ".."
    command     = "python bootstrap.py ${aws_ecr_repository.api.repository_url} active"
  }
  lifecycle { replace_triggered_by = [aws_ecr_repository.api] }
}
resource "aws_iam_role" "execution" {
  depends_on = [aws_budgets_budget.first]
  name       = "flightlab-execution"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Principal = { Service = "ecs-tasks.amazonaws.com" }, Action = "sts:AssumeRole"
  }] })
}
resource "aws_iam_role_policy_attachment" "exec" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
resource "aws_iam_role_policy" "ssm" {
  role = aws_iam_role.execution.id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Action = ["ssm:GetParameters"], Resource = [for p in aws_ssm_parameter.secret : p.arn]
  }] })
}
resource "aws_cloudwatch_log_group" "api" {
  depends_on        = [aws_budgets_budget.first]
  name              = "/ecs/flightlab"
  retention_in_days = 7
}
resource "aws_ecs_cluster" "api" {
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
  depends_on = [aws_budgets_budget.first]
  name       = "flightlab"
}
resource "aws_ecs_task_definition" "api" {
  depends_on               = [terraform_data.build]
  family                   = "flightlab"
  cpu                      = "256"
  memory                   = "512"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  execution_role_arn       = aws_iam_role.execution.arn
  container_definitions = jsonencode([{
    name         = "api", essential = true, image = "${aws_ecr_repository.api.repository_url}:active",
    portMappings = [{ containerPort = 8000 }],
    environment  = [{ name = "CACHE_ENABLED", value = var.cache_enabled ? "1" : "0" }, { name = "DB_HOST", value = aws_db_instance.db.address }],
    secrets      = [for k, p in aws_ssm_parameter.secret : { name = k, valueFrom = p.arn }],
    logConfiguration = { logDriver = "awslogs", options = {
      awslogs-group = aws_cloudwatch_log_group.api.name, awslogs-region = "eu-central-1", awslogs-stream-prefix = "api"
    } }
  }])
}
resource "aws_ecs_service" "api" {
  lifecycle { ignore_changes = [desired_count] }
  name                              = "flightlab"
  cluster                           = aws_ecs_cluster.api.id
  task_definition                   = aws_ecs_task_definition.api.arn
  desired_count                     = 1
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 60
  wait_for_steady_state             = true
  timeouts { create = "20m" }
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = local.private
    security_groups  = [aws_security_group.sg["api"].id]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.api.arn
    container_name   = "api"
    container_port   = 8000
  }
  depends_on = [aws_lb_listener.http, aws_iam_role_policy.ssm, aws_iam_role_policy_attachment.exec, aws_route_table_association.app, aws_vpc_security_group_ingress_rule.allow, aws_vpc_security_group_egress_rule.allow, aws_vpc_security_group_egress_rule.https]
}
