# Chapter 16: A network ACL for the database

Your folder: `labs/todo-app` → `modules/network/nacl.tf`

## About this lab

**Purpose:** add a second, subnet-wide layer of defence around the database subnets: a **network ACL**. You learn how it differs from a security group (chapter 19), and how a "test switch" variable lets you turn a rule on and off.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **NACL** | **Network Access Control List** | A firewall for a whole **subnet**. Rules have **numbers** and are checked from the lowest up; the **first match wins**. There are **allow** and **deny** rules. It is **stateless**: replies need their own rule. | `todo-nacl-db` on `db-a` and `db-b`: only Postgres from the app subnets gets in. |
| **Ephemeral ports** | | The random high port (1024–65535) a client uses for its side of a connection. The server's reply goes back to it. | The NACL's outbound rule must allow these, or every reply is dropped. |

**What you build:** one NACL with 2 inbound and 2 outbound rules, attached to the two db subnets, plus a switch that adds DENY rules.

**What you'll be able to do by the end:**

- Explain NACL vs security group: subnet vs network interface, stateless vs stateful, numbered allow/deny vs allow-only.
- Write rules for both directions, including ephemeral ports.
- Generate blocks from a list with `dynamic`, and turn a block on and off with a variable.

## 16.1 NACL vs security group

| | Network ACL (this chapter) | Security group (chapter 19) |
|---|---|---|
| Protects | A whole **subnet** | One **network interface** (one task, one server) |
| Rules | **Allow and deny**, numbered, first match wins | **Allow only**; anything not allowed is refused |
| Replies | **Stateless**: a reply is a new packet that needs its own rule | **Stateful**: replies to allowed traffic always pass |
| Default | The VPC's default NACL allows everything | A new group allows nothing in |
| Typical use | Coarse guard rails ("nothing but Postgres reaches the db subnets") | The real, fine-grained rules |

The database conversation, as the NACL sees it:

```
backend 10.0.11.25:49152 ──▶ db 10.0.21.10:5432     inbound:  TCP 5432 from 10.0.11.0/24   → rule 100 allow
backend 10.0.11.25:49152 ◀── db 10.0.21.10:5432     outbound: TCP 49152 to 10.0.11.0/24    → rule 100 allow (1024-65535)
```

Without the outbound rule the database would receive the question but its answer would be dropped.

## 16.2 The code

**New file** `modules/network/nacl.tf`:

```hcl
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
```

A **`dynamic` block** writes a nested block (here `ingress` or `egress`) once per item of a list. Inside, the item is `ingress.value` (named after the block). `for_each = condition ? list : []` is the usual way to make a block optional: an empty list means no block at all.

A new file in the module folder is part of the module automatically: Terraform reads every `.tf` file in the folder. `nacl.tf` can use `aws_vpc.this` from `main.tf`.

**Add to** `modules/network/variables.tf`:

```hcl
variable "nacl_db_deny_test" {
  description = "Test switch: true adds a DENY for Postgres from the app subnets to the db NACL."
  type        = bool
  default     = false
}
```

**Add to** `modules/network/outputs.tf`:

```hcl
output "db_nacl_id" {
  description = "ID of the database subnets' network ACL"
  value       = aws_network_acl.db.id
}
```

**Add to** `envs/local/variables.tf`:

```hcl
variable "nacl_db_deny_test" {
  description = "Chapter 16 test: add a DENY for Postgres from the app subnets to the db NACL"
  type        = bool
  default     = false
}
```

**Replace** in `envs/local/main.tf`:

```hcl
module "network" {
  # Path to the module folder, relative to this file.
  source = "../../modules/network"

  name       = var.name
  vpc_cidr   = var.vpc_cidr
  subnets    = var.subnets
  nat_subnet = var.nat_subnet

  # Chapter 16 test switch, normally false. Run with "-var=nacl_db_deny_test=true" to add the DENY rules.
  nacl_db_deny_test = var.nacl_db_deny_test
}
```

**Add to** `envs/local/outputs.tf`:

```hcl
output "db_nacl_id" {
  description = "ID of the database network ACL"
  value       = module.network.db_nacl_id
}
```

## 16.3 Run it

```powershell
terraform plan
```

```
  # module.network.aws_network_acl.db will be created
  + resource "aws_network_acl" "db" {
      + egress     = [
          + {
              + action          = "allow"
              + cidr_block      = "10.0.11.0/24"
              + from_port       = 1024
              + protocol        = "tcp"
              + rule_no         = 100
              + to_port         = 65535
            },
          ...
        ]
      + ingress    = [
          + {
              + action          = "allow"
              + cidr_block      = "10.0.11.0/24"
              + from_port       = 5432
              + protocol        = "tcp"
              + rule_no         = 100
              + to_port         = 5432
            },
          ...
        ]
      + subnet_ids = [
          + "subnet-31de741c",
          + "subnet-7deea5d0",
        ]
      ...
    }

Plan: 1 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + db_nacl_id     = (known after apply)
```

```powershell
terraform apply
```

```
module.network.aws_network_acl.db: Creating...
module.network.aws_network_acl.db: Creation complete after 0s [id=acl-b53ad46796dd84eb4]

Apply complete! Resources: 1 added, 0 changed, 0 destroyed.
```

## 16.4 Look at it

The Floci UI has **no NACL page** (chapter 9). Use the CLI:

```powershell
$nacl = terraform output -raw db_nacl_id
aws ec2 describe-network-acls --network-acl-ids $nacl --query "NetworkAcls[0].Entries[].[Egress,RuleNumber,RuleAction,CidrBlock,PortRange.From,PortRange.To]" --output table
```

```
--------------------------------------------------------------
|                     DescribeNetworkAcls                    |
+-------+--------+--------+----------------+-------+---------+
|  False|  32767 |  deny  |  0.0.0.0/0     |  None |  None   |
|  True |  32767 |  deny  |  0.0.0.0/0     |  None |  None   |
|  True |  100   |  allow |  10.0.11.0/24  |  1024 |  65535  |
|  True |  101   |  allow |  10.0.12.0/24  |  1024 |  65535  |
|  False|  101   |  allow |  10.0.12.0/24  |  5432 |  5432   |
|  False|  100   |  allow |  10.0.11.0/24  |  5432 |  5432   |
+-------+--------+--------+----------------+-------+---------+
```

Read the table: `False` = inbound, `True` = outbound. Rule `32767` is the built-in `*` rule that denies everything else.

Which subnets use it?

```powershell
aws ec2 describe-network-acls --network-acl-ids $nacl --query "NetworkAcls[0].Associations[].SubnetId"
```

You get the two IDs of `db-a` and `db-b` (compare with `terraform output subnet_ids`). The other four subnets still use the VPC's default NACL.

## 16.5 Try it: the deny switch

```powershell
terraform apply "-var=nacl_db_deny_test=true"
```

```
  # module.network.aws_network_acl.db will be updated in-place
  ~ resource "aws_network_acl" "db" {
        id         = "acl-b53ad46796dd84eb4"
      ~ ingress    = [
          ...
          + {
              + action          = "deny"
              + cidr_block      = "10.0.11.0/24"
              + from_port       = 5432
              + protocol        = "tcp"
              + rule_no         = 50
              + to_port         = 5432
            },
          + {
              + action          = "deny"
              + cidr_block      = "10.0.12.0/24"
              + from_port       = 5432
              + protocol        = "tcp"
              + rule_no         = 51
              + to_port         = 5432
            },
        ]
        # (7 unchanged attributes hidden)
    }

Plan: 0 to add, 1 to change, 0 to destroy.
...
Apply complete! Resources: 0 added, 1 changed, 0 destroyed.
```

`~` means the NACL is **changed in place**, not recreated. (The full plan also lists the two allow rules as removed and added again: Terraform compares the whole set of rules, and AWS stores `tcp` as protocol number `6`. Nothing really happens to them.) Run the `describe-network-acls ... Entries` command again:

```
--------------------------------------------------------------
|                     DescribeNetworkAcls                    |
+-------+--------+--------+----------------+-------+---------+
|  False|  32767 |  deny  |  0.0.0.0/0     |  None |  None   |
|  True |  32767 |  deny  |  0.0.0.0/0     |  None |  None   |
|  True |  100   |  allow |  10.0.11.0/24  |  1024 |  65535  |
|  True |  101   |  allow |  10.0.12.0/24  |  1024 |  65535  |
|  False|  101   |  allow |  10.0.12.0/24  |  5432 |  5432   |
|  False|  100   |  allow |  10.0.11.0/24  |  5432 |  5432   |
|  False|  51    |  deny  |  10.0.12.0/24  |  5432 |  5432   |
|  False|  50    |  deny  |  10.0.11.0/24  |  5432 |  5432   |
+-------+--------+--------+----------------+-------+---------+
```

Rules 50 and 51 (deny) come before 100 and 101 (allow). On real AWS the first match wins, so **the backend could no longer reach the database**. Switch it off again:

```powershell
terraform apply
```

**Floci note:** Floci stores and shows the rules but does **not** enforce NACLs. On Floci the backend would still reach the database with rule 50 on. You'll see blocking traffic for real with security groups in chapter 23.

## 16.6 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Too many command line arguments` | PowerShell split `-var=nacl_db_deny_test=true` | Quote it: `"-var=nacl_db_deny_test=true"` |
| A plan that keeps changing the NACL | You mixed inline rules with separate `aws_network_acl_rule` resources | Use only one style per NACL (here: inline) |

Next: [Chapter 17: A private bucket for uploads](17-storage.md).
