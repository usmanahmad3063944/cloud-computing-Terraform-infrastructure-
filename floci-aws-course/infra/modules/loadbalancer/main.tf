# Load balancer module: the single public entrance of the app.
#   browser --80--> ALB --/api/*--> target group "backend"  (port 8000)
#                       --the rest--> target group "frontend" (port 80)
# Floci 2.5.0: the ALB runs inside the Floci container. floci/compose.yaml publishes its port 80 as
# http://localhost:8080. Its security group is stored but not enforced.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "vpc_id" {
  description = "VPC of the target groups"
  type        = string
}

variable "subnet_ids" {
  description = "Public subnets for the ALB. AWS requires at least two Availability Zones."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "An Application Load Balancer needs subnets in at least two Availability Zones."
  }
}

variable "security_group_id" {
  description = "Security group of the ALB (sg-alb)"
  type        = string
}

variable "targets" {
  description = "Target groups to create: the port the tasks listen on and the page that proves they are alive"
  type = map(object({
    port        = number
    health_path = string
  }))
}

variable "default_target" {
  description = "Key in var.targets that receives every request no rule matches"
  type        = string
}

variable "path_rules" {
  description = "Path patterns per target, e.g. { backend = [\"/api/*\"] }"
  type        = map(list(string))
  default     = {}
}

# ---------------------------------------------------------------- the load balancer
resource "aws_lb" "this" {
  name               = "${var.name}-alb"
  load_balancer_type = "application" # works with HTTP, so it can route by path
  internal           = false         # reachable from the internet
  subnets            = var.subnet_ids
  security_groups    = [var.security_group_id]
  # Remove malformed HTTP headers instead of passing them to the app.
  drop_invalid_header_fields = true
  tags                       = { Name = "${var.name}-alb" }
}

# ---------------------------------------------------------------- target groups
# A target group is the list of tasks the ALB may send requests to. ECS adds and removes tasks.
resource "aws_lb_target_group" "this" {
  for_each = var.targets

  name     = "${var.name}-tg-${each.key}"
  vpc_id   = var.vpc_id
  port     = each.value.port
  protocol = "HTTP"
  # "ip": awsvpc tasks have their own IP address. ("instance" is for EC2 instances.)
  target_type = "ip"
  # When a task is removed, give its running requests 10 s to finish (default 300 s: slow in class).
  deregistration_delay = 10

  # The ALB calls this page on every task. Only healthy tasks get traffic.
  health_check {
    path                = each.value.health_path
    matcher             = "200"
    interval            = 10 # seconds between checks
    timeout             = 5  # seconds to wait for an answer
    healthy_threshold   = 2  # good answers in a row before "healthy"
    unhealthy_threshold = 3  # bad answers in a row before "unhealthy"
  }

  tags = { Name = "${var.name}-tg-${each.key}" }
}

# ---------------------------------------------------------------- listener and rules
# The listener accepts connections on port 80. (A real site adds HTTPS on 443 with an ACM certificate.)
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this[var.default_target].arn
  }

  tags = { Name = "${var.name}-http" }
}

# Rules are checked before the default action.
resource "aws_lb_listener_rule" "path" {
  for_each = var.path_rules

  listener_arn = aws_lb_listener.http.arn

  condition {
    path_pattern {
      values = each.value
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this[each.key].arn
  }

  tags = { Name = "${var.name}-rule-${each.key}" }
}

# ---------------------------------------------------------------- outputs
output "dns_name" {
  description = "DNS name of the ALB"
  value       = aws_lb.this.dns_name
}

output "target_group_arns" {
  description = "Target group ARN by name. ECS services register their tasks here."
  value       = { for key, group in aws_lb_target_group.this : key => group.arn }
  # An ECS service can only use a target group that is attached to a listener.
  depends_on = [aws_lb_listener.http, aws_lb_listener_rule.path]
}
