# Values other modules need (security groups, ECS services, the ALB, ...).

output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "IP range of the VPC"
  value       = aws_vpc.this.cidr_block
}

output "subnet_ids" {
  description = "Every subnet ID, keyed by name (public-a, app-a, db-a, ...)"
  value       = { for k, s in aws_subnet.this : k => s.id }
}

output "nat_gateway_id" {
  description = "ID of the NAT gateway"
  value       = aws_nat_gateway.this.id
}

output "db_nacl_id" {
  description = "ID of the database subnets' network ACL"
  value       = aws_network_acl.db.id
}
