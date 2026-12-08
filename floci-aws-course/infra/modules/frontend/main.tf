# Frontend module: nginx serving the built React app, as an ECS service.
# It needs no settings, no secrets and no task role: it only serves files. The browser calls /api/*
# on the ALB, so the frontend tasks never talk to the backend or the database.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "cluster_arn" {
  description = "ECS cluster that runs the service"
  type        = string
}

variable "image" {
  description = "Frontend image: <ECR repository URL>:<tag>"
  type        = string
}

variable "subnet_ids" {
  description = "Private app subnets (one per Availability Zone)"
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group of the frontend tasks (sg-frontend)"
  type        = string
}

variable "execution_role_arn" {
  description = "Used by ECS to pull the image and write logs"
  type        = string
}

variable "target_group_arn" {
  description = "ALB target group the tasks register in"
  type        = string
}

variable "desired_count" {
  description = "How many frontend tasks to run"
  type        = number
  default     = 1
}

variable "log_retention_days" {
  description = "Days to keep the logs"
  type        = number
  default     = 7
}

data "aws_region" "current" {}

resource "aws_cloudwatch_log_group" "frontend" {
  name              = "/${var.name}/frontend"
  retention_in_days = var.log_retention_days
  tags              = { Name = "/${var.name}/frontend" }
}

resource "aws_ecs_task_definition" "frontend" {
  family                   = "${var.name}-frontend"
  requires_compatibilities = ["FARGATE"]
  # awsvpc: the task gets its own network interface, so security groups apply to the task itself.
  network_mode       = "awsvpc"
  cpu                = 256 # 0.25 vCPU
  memory             = 512 # MiB
  execution_role_arn = var.execution_role_arn

  container_definitions = jsonencode([{
    name      = "frontend"
    image     = var.image
    essential = true
    portMappings = [{
      containerPort = 80
      protocol      = "tcp"
    }]
    # Send nginx's output to CloudWatch Logs (/todo/frontend).
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.frontend.name
        "awslogs-region"        = data.aws_region.current.region
        "awslogs-stream-prefix" = "frontend"
      }
    }
  }])

  tags = { Name = "${var.name}-frontend" }
}

resource "aws_ecs_service" "frontend" {
  name            = "${var.name}-frontend"
  cluster         = var.cluster_arn
  task_definition = aws_ecs_task_definition.frontend.arn
  launch_type     = "FARGATE"
  desired_count   = var.desired_count

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = [var.security_group_id]
    assign_public_ip = false # private subnets only; the ALB is the entrance
  }

  # Register every running task in the ALB's target group.
  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "frontend"
    container_port   = 80
  }

  # If new tasks keep failing, stop the deployment and go back to the last working version.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # Make `terraform apply` wait until the tasks are actually running.
  wait_for_steady_state = true

  tags = { Name = "${var.name}-frontend" }
}

output "service_name" {
  description = "Name of the ECS service"
  value       = aws_ecs_service.frontend.name
}

output "log_group" {
  description = "CloudWatch log group of the frontend"
  value       = aws_cloudwatch_log_group.frontend.name
}
