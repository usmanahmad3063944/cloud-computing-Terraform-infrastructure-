# Network ACL for the database subnets.
# Floci note: Floci STORES these rules and shows them through the API, but does not filter packets
# with them. On real AWS they are enforced.

locals {
  # CIDRs of the app subnets: the only places allowed to talk to the database.
  app_cidrs = [for k, s in var.subnets : s.cidr if s.tier == "app"]
  # IDs of the db subnets this NACL is attached to.
  db_subnet_ids = [for k, s in var.subnets : aws_subnet.this[k].id if s.tier == "db"]
}

resource "aws_network_acl" "db" {
  vpc_id = aws_vpc.this.id
  # Attaching the NACL to a subnet replaces that subnet's link to the VPC's default NACL.
  subnet_ids = local.db_subnet_ids

  # TEST ONLY: when var.nacl_db_deny_test is true, add a DENY for Postgres from the app subnets
  # with a LOWER number (50) than the allow rules (100+), so it is checked first and wins.
  # On real AWS this cuts the backend off from the database. "dynamic" creates the block 0 or n times.
  dynamic "ingress" {
    for_each = var.nacl_db_deny_test ? local.app_cidrs : []
    content {
      rule_no    = 50 + index(local.app_cidrs, ingress.value)
      action     = "deny"
      protocol   = "tcp"
      cidr_block = ingress.value
      from_port  = 5432
      to_port    = 5432
    }
  }

  # Allow Postgres (TCP 5432) IN from each app subnet. Rule numbers 100, 101, ...
  dynamic "ingress" {
    for_each = local.app_cidrs
    content {
      rule_no    = 100 + index(local.app_cidrs, ingress.value)
      action     = "allow"
      protocol   = "tcp"
      cidr_block = ingress.value
      from_port  = 5432
      to_port    = 5432
    }
  }

  # Allow the database's REPLIES back OUT to the app subnets. The client picked a random high
  # ("ephemeral") source port, so the reply goes to that port. 1024-65535 covers every OS.
  # Without this rule the stateless NACL would drop every reply.
  dynamic "egress" {
    for_each = local.app_cidrs
    content {
      rule_no    = 100 + index(local.app_cidrs, egress.value)
      action     = "allow"
      protocol   = "tcp"
      cidr_block = egress.value
      from_port  = 1024
      to_port    = 65535
    }
  }

  # No other rules: the built-in "*" rule denies everything else (SSH, other ports, the internet).

  tags = { Name = "${var.name}-nacl-db" }
}
