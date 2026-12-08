# Printed after `terraform apply` and available with `terraform output`.
# Each chapter adds its outputs below.

output "vpc_id" {
  description = "ID of the course VPC"
  value       = module.network.vpc_id
}

output "subnet_ids" {
  description = "Subnet IDs by name"
  value       = module.network.subnet_ids
}

output "nat_gateway_id" {
  description = "ID of the NAT gateway"
  value       = module.network.nat_gateway_id
}

output "db_nacl_id" {
  description = "ID of the database network ACL"
  value       = module.network.db_nacl_id
}

output "attachments_bucket" {
  description = "Name of the S3 bucket for todo attachments"
  value       = module.storage.bucket_name
}

output "task_execution_role_arn" {
  description = "ECS task execution role"
  value       = module.security.task_execution_role_arn
}

output "backend_task_role_arn" {
  description = "Backend ECS task role"
  value       = module.security.backend_task_role_arn
}

output "security_group_ids" {
  description = "Security group IDs by tier"
  value       = module.security.security_group_ids
}

output "ecr_repository_urls" {
  description = "ECR repository URL by name (push images here; task definitions pull from here)"
  value       = module.registry.repository_urls
}

output "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  value       = module.cluster.cluster_name
}

output "db_host" {
  description = "DNS name of the database inside the VPC"
  value       = module.database.db_host
}

output "db_password_parameter_arn" {
  description = "SSM parameter with the database password (the value is never shown by Terraform)"
  value       = module.database.db_password_parameter_arn
}

output "db_efs_id" {
  description = "EFS file system with the database files"
  value       = module.database.efs_id
}

output "alb_dns_name" {
  description = "DNS name of the load balancer"
  value       = module.loadbalancer.dns_name
}

output "app_url" {
  description = "Open this in the browser (floci/compose.yaml publishes the ALB's port 80 as 8080)"
  value       = "http://localhost:8080"
}

output "ec2_lab" {
  description = "EC2 lab instance (null when ec2_lab_enabled = false)"
  value = var.ec2_lab_enabled ? {
    instance_id       = module.ec2_lab[0].instance_id
    private_ip        = module.ec2_lab[0].private_ip
    ami_id            = module.ec2_lab[0].ami_id
    security_group_id = module.ec2_lab[0].security_group_id
  } : null
}
