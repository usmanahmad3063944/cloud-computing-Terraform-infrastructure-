# Security groups: one per tier, each allowing only the traffic the tier needs.
#   internet --80--> sg-alb --80--> sg-frontend
#                          --8000--> sg-backend --5432--> sg-db --2049--> sg-efs
# A rule "from sg-X" means "from any network interface that has sg-X attached". That is better than
# IP ranges: task IPs change on every restart, the group membership does not.
# We use one resource per rule (aws_vpc_security_group_ingress_rule / _egress_rule): the style the
# AWS provider recommends. Inline rules inside aws_security_group are discouraged.

# ---------------------------------------------------------------- the groups
resource "aws_security_group" "alb" {
  name        = "${var.name}-sg-alb"
  description = "Application Load Balancer: HTTP from anywhere"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg-alb", Tier = "alb" }
}

resource "aws_security_group" "frontend" {
  name        = "${var.name}-sg-frontend"
  description = "Frontend tasks (nginx + React): HTTP from the ALB only"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg-frontend", Tier = "frontend" }
}

resource "aws_security_group" "backend" {
  name        = "${var.name}-sg-backend"
  description = "Backend tasks (FastAPI): port ${var.backend_port} from the ALB only"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg-backend", Tier = "backend" }
}

resource "aws_security_group" "db" {
  name        = "${var.name}-sg-db"
  description = "Database task (Postgres): port 5432 from the backend only"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg-db", Tier = "db" }
}

# The EFS mount targets that hold the database files (chapter 21).
resource "aws_security_group" "efs" {
  name        = "${var.name}-sg-efs"
  description = "EFS mount targets: NFS from the database task only"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-sg-efs", Tier = "db" }
}

# ---------------------------------------------------------------- inbound rules
# Internet -> ALB on port 80.
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from anywhere"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

# ALB -> frontend on port 80.
resource "aws_vpc_security_group_ingress_rule" "frontend_from_alb" {
  security_group_id            = aws_security_group.frontend.id
  description                  = "HTTP from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb.id
}

# ALB -> backend on the API port (8000). The frontend NEVER talks to the backend directly:
# the browser calls /api/* on the ALB, and the ALB forwards it.
resource "aws_vpc_security_group_ingress_rule" "backend_from_alb" {
  security_group_id            = aws_security_group.backend.id
  description                  = "API from the ALB"
  ip_protocol                  = "tcp"
  from_port                    = var.backend_port
  to_port                      = var.backend_port
  referenced_security_group_id = aws_security_group.alb.id
}

# FLOCI ONLY: the load balancer -> frontend and backend, from the Floci container's address.
# Floci runs the load balancer INSIDE its own container, which is not a member of sg-alb, so the two
# "from sg-alb" rules above never match on Floci. These rules allow exactly that one address.
# Only created when var.floci_alb_source_cidr is set (envs/local). On real AWS leave it null: the
# "from sg-alb" rules are enough there, and these rules disappear.
# The address is a /32 (one address): the frontend tasks are on the same Docker network, so a wider
# range would let the frontend reach the backend directly, which the design forbids.
resource "aws_vpc_security_group_ingress_rule" "floci_alb_to_tier" {
  for_each = var.floci_alb_source_cidr == null ? {} : {
    frontend = { group = aws_security_group.frontend.id, port = 80 }
    backend  = { group = aws_security_group.backend.id, port = var.backend_port }
  }

  security_group_id = each.value.group
  description       = "FLOCI ONLY: load balancer inside the Floci container"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = var.floci_alb_source_cidr
  tags              = { FlociOnly = "true" }
}

# Backend -> database on 5432. Nothing else may reach the database.
# Test switch: var.db_allow_backend = false removes this rule, to watch the backend lose access (chapter 23).
resource "aws_vpc_security_group_ingress_rule" "db_from_backend" {
  count = var.db_allow_backend ? 1 : 0

  security_group_id            = aws_security_group.db.id
  description                  = "Postgres from the backend"
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  referenced_security_group_id = aws_security_group.backend.id
}

# Database task -> EFS on NFS port 2049, so Postgres can mount its data volume.
# Floci note: stored, not enforced (Floci keeps EFS files in a local Docker volume, without NFS).
resource "aws_vpc_security_group_ingress_rule" "efs_from_db" {
  security_group_id            = aws_security_group.efs.id
  description                  = "NFS from the database task"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.db.id
}

# ---------------------------------------------------------------- outbound rules
# Security groups are STATEFUL: replies to allowed inbound traffic always go out. These rules are
# only for connections a tier STARTS itself (the backend calling the DB or S3, the ALB calling
# targets, tasks pulling images). AWS adds "all outbound" to new groups by default, but Terraform
# removes that default, so we declare it explicitly for each group.
# The EFS group gets none: mount targets only answer connections, they never start one.
resource "aws_vpc_security_group_egress_rule" "all_out" {
  for_each = {
    alb      = aws_security_group.alb.id
    frontend = aws_security_group.frontend.id
    backend  = aws_security_group.backend.id
    db       = aws_security_group.db.id
  }

  security_group_id = each.value
  description       = "All outbound"
  ip_protocol       = "-1" # all protocols and ports
  cidr_ipv4         = "0.0.0.0/0"
}
