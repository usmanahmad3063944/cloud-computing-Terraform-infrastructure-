# A map built from all subnets: name => ID.
output "subnet_ids" {
  value = { for k, s in aws_subnet.this : k => s.id }
}

# A list built from the filtered map.
output "app_subnet_ids" {
  value = [for s in values(local.app_subnets) : s.id]
}

output "cidrs_by_tier" {
  value = local.cidrs_by_tier
}

# keys() of a for_each resource: which rules exist.
output "open_ports" {
  value = keys(aws_vpc_security_group_ingress_rule.web)
}

# A conditional resource is a list of 0 or 1. Ask before using [0].
output "internet_gateway_id" {
  value = var.public_access ? aws_internet_gateway.this[0].id : null
}

output "policy_statements" {
  value = [for s in jsondecode(data.aws_iam_policy_document.reports.json).Statement : s.Sid]
}
