# Chapter 19: Security groups

Your folder: `labs/todo-app` → `modules/security/sgs.tf`

## About this lab

**Purpose:** security groups are the firewall you'll use most on AWS. Here you write one per tier and chain them, so each tier accepts traffic **only from the tier in front of it**. In chapter 23, with the app running, you'll watch these rules allow and block real connections.

**AWS services and terms in this lab**

| Service / term | What it is | Why it's in this lab |
|---|---|---|
| **Security group (SG)** | A **stateful** firewall attached to a network interface (one task, one server, one load balancer). Rules only **allow**; anything not allowed is refused. Replies to allowed traffic always pass. | 5 groups: `todo-sg-alb`, `-frontend`, `-backend`, `-db`, `-efs`. |
| **Inbound (ingress) rule** | Who may **start** a connection **to** the group: protocol, port, and a source. | One per arrow in the diagram below. |
| **Outbound (egress) rule** | Where members may start connections **to**. | "All outbound" for the four app groups. |
| **SG reference** | A rule whose source is **another security group**: "anything wearing sg-backend". | Task IPs change on every deploy; membership doesn't. |

**What you build:** 5 security groups, 6 inbound rules, 4 outbound rules, plus 2 rules marked **FLOCI ONLY**.

**What you'll be able to do by the end:**

- Design a tier-to-tier chain of security groups.
- Write rules with `aws_vpc_security_group_ingress_rule` / `_egress_rule`, using SG references.
- Explain why Terraform-made groups need an explicit egress rule.
- Explain the one rule this course adds only because of how Floci works.

## 19.1 The chain

```
internet ──80──▶ sg-alb ──80────▶ sg-frontend
                    └────8000──▶ sg-backend ──5432──▶ sg-db ──2049──▶ sg-efs
```

Read each arrow as an inbound rule on the group it points at:

| Group | Allows in | From | Why |
|---|---|---|---|
| `sg-alb` | TCP 80 | `0.0.0.0/0` (anyone) | It's the public entrance |
| `sg-frontend` | TCP 80 | `sg-alb` | Only the load balancer serves the web page |
| `sg-backend` | TCP 8000 | `sg-alb` | The browser calls `/api/*` on the load balancer, which forwards it. The **frontend never calls the backend** |
| `sg-db` | TCP 5432 | `sg-backend` | Only the API may talk to the database |
| `sg-efs` | TCP 2049 (NFS) | `sg-db` | Only the database mounts its file system (chapter 21) |

Everything else is refused. So even if someone broke into a frontend container, they couldn't reach the backend or the database directly.

## 19.2 The code

**New file** `modules/security/sgs.tf`:

```hcl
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
```

Three new patterns:

- **`count = var.db_allow_backend ? 1 : 0`** (chapter 4): one copy or none. A simple on/off switch for a whole resource. Its address becomes `aws_vpc_security_group_ingress_rule.db_from_backend[0]`.
- **`for_each = condition ? {} : { ... }`**: the same switch for a `for_each` resource. An empty map creates nothing.
- **`ip_protocol = "-1"`** means every protocol and every port.

### Why the FLOCI ONLY rule

On AWS the load balancer has its own network interfaces that wear `sg-alb`, so "from `sg-alb`" matches its traffic. Floci runs the load balancer **inside the Floci container**, and that container isn't a member of any security group. Without an extra rule, nothing could reach the app (the course tested this). So the course gives Floci a **fixed address**, `172.30.0.10` (in `floci/compose.yaml`), and allows exactly that address, `/32`, on the two app ports. The correct AWS rules stay in place. On real AWS you would leave `floci_alb_source_cidr` empty and these two rules wouldn't exist.

**Add to** `modules/security/variables.tf`:

```hcl
variable "vpc_id" {
  description = "VPC the security groups belong to (from the network module)"
  type        = string
}

variable "backend_port" {
  description = "Port the backend API listens on"
  type        = number
  default     = 8000
}

variable "db_allow_backend" {
  description = "Test switch: false removes the backend -> database rule"
  type        = bool
  default     = true
}

variable "floci_alb_source_cidr" {
  description = "FLOCI ONLY: address the Floci load balancer sends from (e.g. 172.30.0.10/32). Leave null on real AWS"
  type        = string
  default     = null

  validation {
    condition     = var.floci_alb_source_cidr == null || can(regex("/32$", var.floci_alb_source_cidr))
    error_message = "Use a single address ending in /32, so only the load balancer is allowed, not the whole network."
  }
}
```

`default = null` means "not set". `can(regex(...))` is true when the regular expression matches, so the validation accepts either nothing or a single `/32` address.

**Add to** `modules/security/outputs.tf`:

```hcl
# Security group IDs, keyed by tier, for the ECS services and the ALB (chapters 21-23).
output "security_group_ids" {
  description = "Security group IDs: alb, frontend, backend, db, efs"
  value = {
    alb      = aws_security_group.alb.id
    frontend = aws_security_group.frontend.id
    backend  = aws_security_group.backend.id
    db       = aws_security_group.db.id
    efs      = aws_security_group.efs.id
  }
}
```

**Add to** `envs/local/variables.tf`:

```hcl
variable "db_allow_backend" {
  description = "Chapter 23 test: false removes the backend -> database security group rule"
  type        = bool
  default     = true
}
```

**Replace** in `envs/local/main.tf`:

```hcl
module "security" {
  source = "../../modules/security"

  name   = var.name
  vpc_id = module.network.vpc_id
  # Test switch, normally true. "-var=db_allow_backend=false" removes backend -> db (chapter 23).
  db_allow_backend       = var.db_allow_backend
  attachments_bucket_arn = module.storage.bucket_arn
  # Classroom: allow `aws sts assume-role` on the task roles so you can test them (chapter 18).
  allow_role_testing = true
  # FLOCI ONLY: Floci's load balancer sends from the Floci container, which has this fixed address
  # (floci/compose.yaml, ipv4_address). Delete this line on real AWS.
  floci_alb_source_cidr = "172.30.0.10/32"
}
```

**Add to** `envs/local/outputs.tf`:

```hcl
output "security_group_ids" {
  description = "Security group IDs by tier"
  value       = module.security.security_group_ids
}
```

## 19.3 Run it

No new module block, so no `init` this time:

```powershell
terraform apply
```

```
  # module.security.aws_security_group.alb will be created
  # module.security.aws_security_group.backend will be created
  # module.security.aws_security_group.db will be created
  # module.security.aws_security_group.efs will be created
  # module.security.aws_security_group.frontend will be created
  # module.security.aws_vpc_security_group_egress_rule.all_out["alb"] will be created
  # module.security.aws_vpc_security_group_egress_rule.all_out["backend"] will be created
  # module.security.aws_vpc_security_group_egress_rule.all_out["db"] will be created
  # module.security.aws_vpc_security_group_egress_rule.all_out["frontend"] will be created
  # module.security.aws_vpc_security_group_ingress_rule.alb_http will be created
  # module.security.aws_vpc_security_group_ingress_rule.backend_from_alb will be created
  # module.security.aws_vpc_security_group_ingress_rule.db_from_backend[0] will be created
  # module.security.aws_vpc_security_group_ingress_rule.efs_from_db will be created
  # module.security.aws_vpc_security_group_ingress_rule.floci_alb_to_tier["backend"] will be created
  # module.security.aws_vpc_security_group_ingress_rule.floci_alb_to_tier["frontend"] will be created
  # module.security.aws_vpc_security_group_ingress_rule.frontend_from_alb will be created

Plan: 16 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 16 added, 0 changed, 0 destroyed.
```

**Try it:** in `envs/local/main.tf`, set `floci_alb_source_cidr = "172.30.0.0/24"` and run `terraform plan`. The validation refuses the whole network:

```
Error: Invalid value for variable

  on main.tf line 39, in module "security":
  39:   floci_alb_source_cidr = "172.30.0.0/24"
    ├────────────────
    │ var.floci_alb_source_cidr is "172.30.0.0/24"

Use a single address ending in /32, so only the load balancer is allowed, not
the whole network.
```

Change it back.

## 19.4 Look at it

**UI:** **Networking** → security groups. Open `todo-sg-db`: one inbound rule, TCP 5432. Open `todo-sg-backend`: two inbound rules on 8000, the sg-alb one and the FLOCI ONLY one with source `172.30.0.10/32`.

**Floci note:** the UI shows a rule whose source is another security group with an empty source (`—`). The CLI shows the group:

```powershell
$sg = terraform output -json security_group_ids | ConvertFrom-Json
aws ec2 describe-security-group-rules --filters "Name=group-id,Values=$($sg.db)" --query "SecurityGroupRules[?!IsEgress].[Description,IpProtocol,FromPort,ReferencedGroupInfo.GroupId]" --output table
```

```
----------------------------------------------------------------------
|                     DescribeSecurityGroupRules                     |
+----------------------------+------+-------+------------------------+
|  Postgres from the backend |  tcp |  5432 |  sg-010dc998d2f01b4e6  |
+----------------------------+------+-------+------------------------+
```

`terraform output -json` prints the map as JSON; `ConvertFrom-Json` turns it into a PowerShell object, so `$sg.db` is the ID of `sg-db`. The rule's source is `sg-backend`'s ID.

Nothing is protected yet, because nothing runs in these groups. Chapter 23 runs the app and proves every arrow, both ways.

## 19.5 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `DependencyViolation` when destroying a group | Something still uses it (a task, or a rule in another group) | Destroy everything with `terraform destroy` (chapter 25), not one group |
| `InvalidPermission.Duplicate` | Two rules with the same protocol, port and source in one group | Remove the duplicate |
| A group with no outbound rule: tasks can't pull images or reach S3 | Terraform removes AWS's default "all outbound" | Keep the `all_out` rules |

Next: [Chapter 20: The image registry](20-ecr.md).
