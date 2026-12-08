# Cluster module: the ECS cluster all app tasks run in, and the private DNS namespace they use to
# find each other (todo.local).
# An ECS cluster is only a named group of tasks and services. With Fargate there are no servers to manage.

variable "name" {
  description = "Prefix for resource names, e.g. todo"
  type        = string
}

variable "vpc_id" {
  description = "VPC the private DNS namespace belongs to. Only that VPC can resolve its names."
  type        = string
}

variable "namespace" {
  description = "Private DNS domain for service discovery, e.g. todo.local"
  type        = string
}

resource "aws_ecs_cluster" "this" {
  name = var.name
  tags = { Name = var.name }
}

# Cloud Map private DNS namespace. Each ECS service that registers here gets a DNS name such as
# db.todo.local that always points to its current task(s), even after a task is replaced and its IP changes.
# AWS (and Floci) back it with a private Route 53 hosted zone, which you can see in the UI.
resource "aws_service_discovery_private_dns_namespace" "this" {
  name        = var.namespace
  description = "Service discovery for the ${var.name} app"
  vpc         = var.vpc_id
  tags        = { Name = var.namespace }
}

output "cluster_arn" {
  description = "ARN of the ECS cluster"
  value       = aws_ecs_cluster.this.arn
}

output "cluster_name" {
  description = "Name of the ECS cluster"
  value       = aws_ecs_cluster.this.name
}

output "namespace_id" {
  description = "ID of the Cloud Map namespace (services register here)"
  value       = aws_service_discovery_private_dns_namespace.this.id
}

output "namespace_name" {
  description = "DNS domain of the namespace"
  value       = aws_service_discovery_private_dns_namespace.this.name
}
