# Chapter 15: The network

Your folder: `labs/todo-app` → new module `modules/network`

## About this lab

**Purpose:** every AWS resource that has an IP address lives in a network you define. Here you build the todo app's network: a **VPC** split into **subnets** in two **Availability Zones**, a door to the internet, and the **route tables** that decide which subnets may use it. It is also your first **module**.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **VPC** | **Virtual Private Cloud** | Your own private network inside AWS, with an IP range you choose (a **CIDR** block such as `10.0.0.0/16`). Nothing gets in or out unless you add gateways and routes. | `todo-vpc`, `10.0.0.0/16`: about 65,000 addresses. |
| **Subnet** | | A slice of the VPC's range in **one** Availability Zone. A **public** subnet has a route to the internet gateway; a **private** subnet doesn't. | 6 subnets: 2 public (load balancer), 2 app (frontend, backend), 2 db (database). |
| **AZ** | **Availability Zone** | A separate data centre inside a region, with its own power and network. Using two AZs keeps the app up if one fails. | `us-east-1a` and `us-east-1b`. |
| **CIDR** | **Classless Inter-Domain Routing** | The notation for an IP range: `10.0.1.0/24` = the 256 addresses `10.0.1.0`–`10.0.1.255`. The number after `/` is how many leading bits are fixed: `/16` is big, `/24` is small. | Every VPC and subnet range. |
| **IGW** | **Internet Gateway** | The VPC's door to the internet, both ways. | `todo-igw`. Public subnets route to it. |
| **NAT gateway** | **Network Address Translation** | Lets private subnets open connections **out** (e.g. to download an image) while nothing on the internet can open a connection **in**. It sits in a public subnet and uses a fixed public IP, an **Elastic IP** (**EIP**). | `todo-nat` in `public-a`. |
| **Route table** | | Rules that say where traffic for each destination goes. Each subnet uses one route table. | `todo-rt-public` (internet → IGW) and `todo-rt-private` (internet → NAT). |

**What you build:** 18 resources: the VPC, 6 subnets, an internet gateway, an Elastic IP, a NAT gateway, 2 route tables and 6 route table associations.

**What you'll be able to do by the end:**

- Read CIDR ranges and plan subnets inside a VPC.
- Explain public vs private subnets, and what the internet gateway and the NAT gateway each do.
- Write a module with its own variables and outputs, and call it from `envs/local`.
- Build many similar resources from one map with `for_each`, and filter maps with `for` expressions.

## 15.1 The plan for the addresses

| Subnet | CIDR | AZ | Tier | What goes in it |
|---|---|---|---|---|
| `public-a` | `10.0.1.0/24` | us-east-1a | public | Load balancer, NAT gateway |
| `public-b` | `10.0.2.0/24` | us-east-1b | public | Load balancer (an ALB needs two AZs) |
| `app-a` | `10.0.11.0/24` | us-east-1a | app | Frontend and backend tasks |
| `app-b` | `10.0.12.0/24` | us-east-1b | app | Frontend and backend tasks |
| `db-a` | `10.0.21.0/24` | us-east-1a | db | Database task |
| `db-b` | `10.0.22.0/24` | us-east-1b | db | Spare (a standby database would go here) |

The numbering is a habit worth copying: `1x` public, `1x` app, `2x` db. You can tell the tier from the address alone.

How traffic moves (on real AWS):

```
internet ⇄ IGW ⇄ public subnets (route 0.0.0.0/0 → IGW)
                     └─ NAT gateway ◀── app and db subnets (route 0.0.0.0/0 → NAT): out only
```

`0.0.0.0/0` means "every address": the route for anything not inside the VPC. Traffic *inside* the VPC (`10.0.0.0/16`) always works through a built-in `local` route that every route table has.

## 15.2 The module

```powershell
New-Item -ItemType Directory modules\network -Force | Out-Null
```

(Run it in `labs\todo-app`.)

**New file** `modules/network/variables.tf`:

```hcl
# Inputs for the network module. The values themselves live in envs/local/terraform.tfvars,
# so the same module could build a second environment with different numbers.

variable "name" {
  description = "Short prefix for every resource name and Name tag, e.g. \"todo\""
  type        = string
}

variable "vpc_cidr" {
  description = "IP range of the whole VPC. Every subnet must fit inside it."
  type        = string
}

variable "subnets" {
  description = <<-EOT
    The subnets to create, keyed by a short name (e.g. "public-a").
    tier = "public" (ALB, NAT gateway), "app" (frontend/backend tasks) or "db" (database).
    az   = the Availability Zone the subnet lives in.
  EOT
  type = map(object({
    cidr = string
    az   = string
    tier = string
  }))

  # Catch typos early: Terraform refuses to plan if a tier is not one of the three we use.
  validation {
    condition     = alltrue([for s in values(var.subnets) : contains(["public", "app", "db"], s.tier)])
    error_message = "Each subnet's tier must be \"public\", \"app\" or \"db\"."
  }
}

variable "nat_subnet" {
  description = "Key of the public subnet that holds the single NAT gateway (one NAT keeps costs low on real AWS)."
  type        = string
}
```

`<<-EOT ... EOT` is a **heredoc**: a string over several lines. The `-` removes the indentation.

**New file** `modules/network/main.tf`:

```hcl
# Network module: one VPC, its subnets, an internet gateway, a NAT gateway and two route tables.
# Floci note: Floci STORES routes, the IGW and the NAT gateway so you can see and inspect them, but it
# does not route packets through them. On real AWS they decide where traffic can go.

# Group the subnets by tier, so the rest of the file can say "all public subnets" etc.
locals {
  public_subnets  = { for k, s in var.subnets : k => s if s.tier == "public" }
  private_subnets = { for k, s in var.subnets : k => s if s.tier != "public" }
}

# The VPC: our own private network inside AWS. Nothing can reach it until we add gateways and routes.
resource "aws_vpc" "this" {
  # The address range every subnet is carved from.
  cidr_block = var.vpc_cidr
  # Let AWS's DNS server answer inside the VPC (needed for service names like db.todo.local later).
  enable_dns_support = true
  # Give resources DNS names as well as IP addresses.
  enable_dns_hostnames = true

  tags = { Name = "${var.name}-vpc" }
}

# One subnet per entry in var.subnets. for_each creates them all from one block,
# and the map key ("public-a", "app-b", ...) becomes part of each resource address.
resource "aws_subnet" "this" {
  for_each = var.subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  # Only public subnets hand out public IP addresses automatically.
  map_public_ip_on_launch = each.value.tier == "public"

  tags = {
    Name = "${var.name}-${each.key}"
    # Tier tag so you can filter subnets by role in the CLI or UI.
    Tier = each.value.tier
  }
}

# Internet gateway: the VPC's door to the internet. Public subnets route 0.0.0.0/0 through it.
resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-igw" }
}

# Elastic IP: a fixed public address for the NAT gateway.
resource "aws_eip" "nat" {
  # "vpc" domain = an address for use inside a VPC (the only kind new accounts get).
  domain = "vpc"
  tags   = { Name = "${var.name}-nat-eip" }

  # On real AWS the EIP needs the internet gateway to exist first.
  depends_on = [aws_internet_gateway.this]
}

# NAT gateway: lets private subnets start connections OUT to the internet (e.g. to download updates)
# while nothing on the internet can start a connection IN. It must sit in a public subnet.
resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.this[var.nat_subnet].id
  tags          = { Name = "${var.name}-nat" }

  depends_on = [aws_internet_gateway.this]
}

# Public route table: "anything not inside the VPC goes to the internet gateway".
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.name}-rt-public" }
}

# Private route table: "anything not inside the VPC goes to the NAT gateway" (outbound only).
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this.id
  }

  tags = { Name = "${var.name}-rt-private" }
}

# Attach every public subnet to the public route table.
resource "aws_route_table_association" "public" {
  for_each       = local.public_subnets
  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.public.id
}

# Attach every app and db subnet to the private route table.
resource "aws_route_table_association" "private" {
  for_each       = local.private_subnets
  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.private.id
}
```

Three patterns to notice:

- **`"this"`** as the resource name: a module usually has one VPC, so the name only has to be unique inside the module. Outside, its address is `module.network.aws_vpc.this`.
- **`for_each = var.subnets`** (chapter 4) creates one subnet per map entry. `each.key` is `"public-a"`, `each.value.cidr` is `"10.0.1.0/24"`. You refer to one of them as `aws_subnet.this["public-a"]`.
- **`{ for k, s in var.subnets : k => s if s.tier == "public" }`** is a `for` expression: it builds a new map from an old one, keeping only the entries where the `if` is true.

**New file** `modules/network/outputs.tf`:

```hcl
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
```

## 15.3 Call the module

**Add to** `envs/local/variables.tf`:

```hcl
variable "vpc_cidr" {
  description = "IP range of the VPC"
  type        = string
}

variable "subnets" {
  description = "Subnets to create (see modules/network/variables.tf)"
  type = map(object({
    cidr = string
    az   = string
    tier = string
  }))
}

variable "nat_subnet" {
  description = "Public subnet that holds the NAT gateway"
  type        = string
}
```

**Add to** `envs/local/terraform.tfvars`:

```hcl
vpc_cidr = "10.0.0.0/16"

# Two Availability Zones (a and b) so the ALB can span two zones, as AWS requires.
subnets = {
  "public-a" = { cidr = "10.0.1.0/24", az = "us-east-1a", tier = "public" } # ALB, NAT gateway
  "public-b" = { cidr = "10.0.2.0/24", az = "us-east-1b", tier = "public" } # ALB
  "app-a"    = { cidr = "10.0.11.0/24", az = "us-east-1a", tier = "app" }   # frontend, backend
  "app-b"    = { cidr = "10.0.12.0/24", az = "us-east-1b", tier = "app" }   # frontend, backend
  "db-a"     = { cidr = "10.0.21.0/24", az = "us-east-1a", tier = "db" }    # Postgres
  "db-b"     = { cidr = "10.0.22.0/24", az = "us-east-1b", tier = "db" }    # spare (standby database)
}

nat_subnet = "public-a"
```

**Add to** `envs/local/main.tf`:

```hcl
# Chapter 15: VPC, subnets, internet gateway, NAT gateway, route tables.
module "network" {
  # Path to the module folder, relative to this file.
  source = "../../modules/network"

  name       = var.name
  vpc_cidr   = var.vpc_cidr
  subnets    = var.subnets
  nat_subnet = var.nat_subnet
}
```

**Add to** `envs/local/outputs.tf`:

```hcl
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
```

## 15.4 Run it

From `labs\todo-app\envs\local`:

```powershell
terraform init        # a new module block: init registers it
terraform fmt -recursive ..\..
terraform validate
terraform plan
```

```
Terraform will perform the following actions:

  # module.network.aws_eip.nat will be created
  # module.network.aws_internet_gateway.this will be created
  # module.network.aws_nat_gateway.this will be created
  # module.network.aws_route_table.private will be created
  # module.network.aws_route_table.public will be created
  # module.network.aws_route_table_association.private["app-a"] will be created
  ...
  # module.network.aws_subnet.this["app-a"] will be created
  # module.network.aws_subnet.this["app-b"] will be created
  # module.network.aws_subnet.this["db-a"] will be created
  # module.network.aws_subnet.this["db-b"] will be created
  # module.network.aws_subnet.this["public-a"] will be created
  # module.network.aws_subnet.this["public-b"] will be created
  # module.network.aws_vpc.this will be created

Plan: 18 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + nat_gateway_id = (known after apply)
  + subnet_ids     = {
      + app-a    = (known after apply)
      ...
    }
  + vpc_id         = (known after apply)
```

18 resources, all with addresses inside `module.network`. Notice `aws_subnet.this["app-a"]`: the map key is part of the address. Apply:

```powershell
terraform apply
```

```
module.network.aws_vpc.this: Creating...
module.network.aws_eip.nat: Creating...
...
module.network.aws_route_table_association.private["app-a"]: Creation complete after 0s [id=rtbassoc-e1acedf0]

Apply complete! Resources: 18 added, 0 changed, 0 destroyed.

Outputs:

nat_gateway_id = "nat-e224be52eb70d0958"
subnet_ids = {
  "app-a" = "subnet-049d68a5"
  "app-b" = "subnet-4813db51"
  "db-a" = "subnet-31de741c"
  "db-b" = "subnet-7deea5d0"
  "public-a" = "subnet-4a24f0bb"
  "public-b" = "subnet-7bfa7d55"
}
vpc_id = "vpc-d3477781"
```

Your IDs (`vpc-...`, `subnet-...`) will be different: AWS and Floci make new random IDs every time a resource is created. That is why other code refers to `module.network.vpc_id` and never to the ID itself.

**Try it:** in `terraform.tfvars`, change one tier to `"private"` and run `terraform plan`. The validation stops it:

```
Error: Invalid value for variable

  on main.tf line 10, in module "network":
  10:   subnets    = var.subnets
    ├────────────────
    │ var.subnets is map of object with 6 elements

Each subnet's tier must be "public", "app" or "db".

This was checked by the validation rule at
..\..\modules\network\variables.tf:27,3-13.
```

Change it back.

## 15.5 Look at it

**UI:** http://localhost:4500 → **Networking**. You see `todo-vpc` (10.0.0.0/16) next to Floci's default VPC. Open it: the six subnets with their CIDRs and zones, and the two route tables. Open `todo-rt-private`: its `0.0.0.0/0` route points at the NAT gateway.

The UI has no NAT gateway page. Use the CLI:

```powershell
aws ec2 describe-nat-gateways --query "NatGateways[].[Tags[?Key=='Name']|[0].Value,State,NatGatewayAddresses[0].PublicIp]" --output table
aws ec2 describe-subnets --filters "Name=tag:Tier,Values=app" --query "Subnets[].[Tags[?Key=='Name']|[0].Value,CidrBlock,AvailabilityZone]" --output table
```

```
------------------------------------------
|           DescribeNatGateways          |
+----------+-------------+---------------+
|  todo-nat|  available  |  203.0.113.1  |
+----------+-------------+---------------+
----------------------------------------------
|               DescribeSubnets              |
+------------+----------------+--------------+
|  todo-app-a|  10.0.11.0/24  |  us-east-1a  |
|  todo-app-b|  10.0.12.0/24  |  us-east-1b  |
+------------+----------------+--------------+
```

The `--query` option filters the answer (it is a JMESPath expression). The second command uses the `Tier` tag you set to find only the app subnets.

And the remote state from chapter 14 is now filled:

```powershell
aws s3 ls s3://floci-course-tfstate --recursive
```

```
2026-11-29 02:13:20      32404 envs/local/terraform.tfstate
```

**Floci note:** Floci stores the internet gateway, NAT gateway and routes, and shows them, but it does **not** send packets through them. On real AWS a task in an app subnet reaches the internet only through the NAT gateway. The public IP `203.0.113.x` comes from a range reserved for documentation: it isn't a real address.

**Real AWS cost note:** a NAT gateway costs money every hour, even idle (about USD 30+ a month). That's why there is only one, in `public-a`. Production setups often put one in each AZ.

## 15.6 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Module not installed` | You added the module block but didn't run `init` | `terraform init` |
| `Unsupported argument` on the module block | The name doesn't match a `variable` in the module | Check the spelling against `modules/network/variables.tf` |
| `Missing required argument` | The module has a variable without a default that you didn't set | Add it to the module block |
| `Invalid index` on `aws_subnet.this[var.nat_subnet]` | `nat_subnet` isn't one of the keys in `subnets` | Use `"public-a"` |

Next: [Chapter 16: A network ACL for the database](16-nacl.md).
