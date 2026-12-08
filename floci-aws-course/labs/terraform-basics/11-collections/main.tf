# Lab 11: loops over maps and lists, for expressions, dynamic blocks and conditional resources.

# UI: Networking
resource "aws_vpc" "this" {
  cidr_block = var.vpc_cidr
  tags       = { Name = "tf-lab11-vpc", Lab = "11-collections" }
}

# for_each over a MAP OF OBJECTS: one subnet per key. each.key = "app-a", each.value = { cidr, az, tier }.
resource "aws_subnet" "this" {
  for_each = var.subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  tags              = { Name = "tf-lab11-${each.key}", Tier = each.value.tier, Lab = "11-collections" }
}

locals {
  # A map for expression with a filter: keep only the app subnets. The keys come from var.subnets,
  # so Terraform knows them at plan time, even before the subnets exist.
  app_subnets = { for k, s in aws_subnet.this : k => s if startswith(k, "app-") }

  # A list for expression: every tier, once.
  tiers = distinct([for s in values(var.subnets) : s.tier])

  # A for expression inside a for expression: tier => list of its CIDRs.
  cidrs_by_tier = { for t in local.tiers : t => [for s in values(var.subnets) : s.cidr if s.tier == t] }

  # A list turned into a map, so it can feed for_each. Keys must be strings: tostring(80) = "80".
  ingress_by_port = { for r in var.ingress_rules : tostring(r.port) => r }
}

resource "aws_route_table" "app" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "tf-lab11-app", Lab = "11-collections" }
}

# for_each over a filtered map of RESOURCES: one association per app subnet. each.value is a whole subnet.
resource "aws_route_table_association" "app" {
  for_each = local.app_subnets

  subnet_id      = each.value.id
  route_table_id = aws_route_table.app.id
}

# UI: Networking -> security groups
resource "aws_security_group" "web" {
  name        = "tf-lab11-web"
  description = "Web servers: ports from var.ingress_rules"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "tf-lab11-web", Lab = "11-collections" }
}

# One rule per port. Adding a port adds one rule; removing one removes only that rule.
resource "aws_vpc_security_group_ingress_rule" "web" {
  for_each = local.ingress_by_port

  security_group_id = aws_security_group.web.id
  description       = each.value.description
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = var.vpc_cidr
}

# A dynamic block repeats a NESTED block (here: statement) inside one resource or data source.
data "aws_iam_policy_document" "reports" {
  # One statement per bucket in the list.
  dynamic "statement" {
    for_each = var.report_buckets
    content {
      sid       = "ReadBucket${statement.key}" # for a list, .key is the position: 0, 1, ...
      actions   = ["s3:GetObject"]
      resources = ["arn:aws:s3:::${statement.value}/*"]
    }
  }

  # An optional statement: a list with one item when the switch is on, an empty list when it's off.
  dynamic "statement" {
    for_each = var.allow_delete ? [1] : []
    content {
      sid       = "DeleteReports"
      actions   = ["s3:DeleteObject"]
      resources = [for b in var.report_buckets : "arn:aws:s3:::${b}/*"]
    }
  }
}

# UI: Parameter Store. The finished policy, stored so you can see it.
resource "aws_ssm_parameter" "policy" {
  name  = "/tf-lab11/reports-policy"
  type  = "String"
  value = data.aws_iam_policy_document.reports.json
  tags  = { Lab = "11-collections" }
}

# A conditional resource: count = 1 creates it, count = 0 doesn't.
resource "aws_internet_gateway" "this" {
  count = var.public_access ? 1 : 0

  vpc_id = aws_vpc.this.id
  tags   = { Name = "tf-lab11-igw", Lab = "11-collections" }
}
