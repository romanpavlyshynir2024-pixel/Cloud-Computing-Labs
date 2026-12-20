variable "email" { type = string }
variable "repository" {
  type = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9-]+/[a-zA-Z0-9._-]+$", var.repository))
    error_message = "Use OWNER/REPO."
  }
}
resource "aws_budgets_budget" "first" {
  name         = "flightlab-month"
  budget_type  = "COST"
  limit_amount = "5"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.email]
  }
}
resource "aws_vpc" "main" {
  depends_on           = [aws_budgets_budget.first]
  cidr_block           = "10.42.0.0/16"
  enable_dns_hostnames = true
}
data "aws_availability_zones" "az" { state = "available" }
resource "aws_subnet" "net" {
  count             = 6
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(aws_vpc.main.cidr_block, 8, count.index)
  availability_zone = data.aws_availability_zones.az.names[count.index % 2]
}
locals {
  public   = slice(aws_subnet.net[*].id, 0, 2)
  private  = slice(aws_subnet.net[*].id, 2, 4)
  isolated = slice(aws_subnet.net[*].id, 4, 6)
}
resource "aws_internet_gateway" "igw" { vpc_id = aws_vpc.main.id }
resource "aws_eip" "nat" {
  depends_on = [aws_internet_gateway.igw]
  domain     = "vpc"
}
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = local.public[0]
  depends_on    = [aws_route_table_association.web]
}
resource "aws_route_table" "web" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
}
resource "aws_route_table_association" "web" {
  count          = 2
  subnet_id      = local.public[count.index]
  route_table_id = aws_route_table.web.id
}
resource "aws_route_table" "app" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }
}
resource "aws_route_table_association" "app" {
  count          = 2
  subnet_id      = local.private[count.index]
  route_table_id = aws_route_table.app.id
}
resource "aws_security_group" "sg" {
  for_each = toset(["alb", "api", "db"])
  name     = "flightlab-${each.key}"
  vpc_id   = aws_vpc.main.id
}
resource "aws_vpc_security_group_ingress_rule" "web" {
  security_group_id = aws_security_group.sg["alb"].id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}
locals {
  links = {
    api = { src = "alb", port = 8000 }
    db  = { src = "api", port = 5432 }
  }
}
resource "aws_vpc_security_group_ingress_rule" "allow" {
  for_each                     = local.links
  security_group_id            = aws_security_group.sg[each.key].id
  referenced_security_group_id = aws_security_group.sg[each.value.src].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}
resource "aws_vpc_security_group_egress_rule" "allow" {
  for_each                     = local.links
  security_group_id            = aws_security_group.sg[each.value.src].id
  referenced_security_group_id = aws_security_group.sg[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}
resource "aws_vpc_security_group_egress_rule" "https" {
  security_group_id = aws_security_group.sg["api"].id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
resource "aws_lb" "web" {
  name            = "flightlab"
  subnets         = local.public
  security_groups = [aws_security_group.sg["alb"].id]
  depends_on      = [aws_route_table_association.web]
}
resource "aws_lb_target_group" "api" {
  name                 = "flightlab"
  port                 = 8000
  protocol             = "HTTP"
  target_type          = "ip"
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 15
  health_check {
    path              = "/health"
    interval          = 15
    healthy_threshold = 2
  }
}
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}
output "url" { value = "http://${aws_lb.web.dns_name}" }
