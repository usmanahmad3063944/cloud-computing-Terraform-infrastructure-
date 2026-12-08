# Chapter 11: Collections, loops and conditionals

Lab folder: `labs/terraform-basics/11-collections` (`variables.tf`, `terraform.tfvars`, `main.tf`, `outputs.tf`, `providers.tf`, `pitfall.tf.off`)

## About this lab

**Purpose:** real infrastructure is full of "one of these per item": a subnet per zone, a rule per port, a statement per bucket. This chapter shows how to describe them as **data** (a map or a list in a variable) and let Terraform **loop**. It goes further than chapter 4.5: loops over maps of objects, `for` expressions that build and filter collections, `dynamic` blocks, and resources that exist only when a switch is on. Part 2 uses every one of these.

**AWS services in this lab**

| Service | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **VPC** | **Virtual Private Cloud** | Your private network, split into **subnets** (chapter 4). | One VPC and four subnets, made from one map variable. |
| **Route table** | | Decides where a subnet's traffic goes. | One table, associated only with the "app" subnets (a filtered loop). |
| **Security group** | | A firewall around resources (chapter 4). | One inbound rule per port in a list. |
| **Internet gateway** | | Connects a VPC to the internet. | Created only when `public_access = true`. |
| **IAM policy document** | **Identity and Access Management** | A permission policy in JSON (chapter 4). | One statement per bucket, plus an optional one (`dynamic` blocks). Stored in Parameter Store so you can read it. |

**What you build:** a VPC with 4 subnets, a route table with 2 associations, a security group with 2 rules, and a parameter holding a generated policy: 12 resources.

**What you'll be able to do by the end:**

- Create one resource per entry of a **map of objects** with `for_each`, using `each.key` and `each.value`.
- Build, filter and reshape lists and maps with `for` expressions.
- Repeat a nested block with `dynamic`, and switch a block or a whole resource on and off.
- Explain why `for_each` keys must be known at plan time, and how to keep them known.

## 11.1 The data: a map of objects

`variables.tf` declares the shape (chapter 10), `terraform.tfvars` gives the data:

```hcl
variable "subnets" {
  description = "Subnets to create: name => { cidr, az, tier }"
  type = map(object({
    cidr = string
    az   = string
    tier = string
  }))

  validation {
    condition     = alltrue([for s in values(var.subnets) : contains(["public", "app", "db"], s.tier)])
    error_message = "Each subnet's tier must be \"public\", \"app\" or \"db\"."
  }
}
```

```hcl
subnets = {
  "public-a" = { cidr = "10.11.1.0/24", az = "us-east-1a", tier = "public" }
  "app-a"    = { cidr = "10.11.11.0/24", az = "us-east-1a", tier = "app" }
  "app-b"    = { cidr = "10.11.12.0/24", az = "us-east-1b", tier = "app" }
  "db-a"     = { cidr = "10.11.21.0/24", az = "us-east-1a", tier = "db" }
}

ingress_rules = [
  { port = 80, description = "HTTP" },
  { port = 443, description = "HTTPS" },
]

report_buckets = ["tf-lab11-reports", "tf-lab11-exports"]
```

Adding a fifth subnet is one line of data, no new code. Part 2's network (chapter 15) uses exactly this pattern with six subnets.

## 11.2 for_each over a map: each.key and each.value

```hcl
resource "aws_subnet" "this" {
  for_each = var.subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  tags              = { Name = "tf-lab11-${each.key}", Tier = each.value.tier, Lab = "11-collections" }
}
```

For the entry `"app-a" = { cidr = "10.11.11.0/24", ... }`:

- `each.key` is `"app-a"`, the map key;
- `each.value` is the object, so `each.value.cidr` is `"10.11.11.0/24"`.

The resource gets one instance per key: `aws_subnet.this["app-a"]`, `aws_subnet.this["db-a"]` and so on. Elsewhere you read one as `aws_subnet.this["app-a"].id`. All of them together, `aws_subnet.this`, is a **map of subnet objects** with the same keys. That map is what the next sections loop over.

(Chapter 4 used `for_each` over a **set** of strings, where `each.key` and `each.value` are the same string. With a map they differ.)

## 11.3 for expressions: build, filter, reshape

A `for` expression makes a new list or map from an existing one. The brackets decide which one you get:

```hcl
[for s in values(var.subnets) : s.tier]            # [ ... ]  -> a LIST
{ for k, s in var.subnets : k => s.az }            # { ... => ... } -> a MAP (key => value)
[for k, s in var.subnets : k if s.tier == "app"]   # add `if` to FILTER
```

`k, s` names the key and the value as you loop over a map. Over a list, one name is enough (`for r in var.ingress_rules`), or two for the position and the item (`for i, r in ...`).

This lab's `locals`:

```hcl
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
```

| Function | Does | Example |
|---|---|---|
| `values(map)` / `keys(map)` | The map's values / keys, as lists (sorted by key) | `keys(var.subnets)` → `["app-a", "app-b", "db-a", "public-a"]` |
| `startswith(text, prefix)` | Does the text start with this? | `startswith("app-a", "app-")` → `true` |
| `distinct(list)` | Removes duplicates | `["app", "db", "app"]` → `["app", "db"]` |
| `tostring(value)` | Number or bool to text | `tostring(80)` → `"80"` |

**Try expressions in the console** (chapter 8) after `terraform init`; it reads your variables:

```powershell
cd labs\terraform-basics\11-collections
terraform init
terraform console
```

```
> [for k, s in var.subnets : k if s.tier == "app"]
[
  "app-a",
  "app-b",
]
> { for k, s in var.subnets : k => s.az }
{
  "app-a" = "us-east-1a"
  "app-b" = "us-east-1b"
  "db-a" = "us-east-1a"
  "public-a" = "us-east-1a"
}
> local.cidrs_by_tier
{
  "app" = [
    "10.11.11.0/24",
    "10.11.12.0/24",
  ]
  "db" = [
    "10.11.21.0/24",
  ]
  "public" = [
    "10.11.1.0/24",
  ]
}
> [for r in var.ingress_rules : r.port]
[
  80,
  443,
]
```

Type `exit` to leave.

## 11.4 Loop over other resources

`local.app_subnets` is a map of **subnet resources**, filtered. It feeds another `for_each`:

```hcl
resource "aws_route_table_association" "app" {
  for_each = local.app_subnets

  subnet_id      = each.value.id
  route_table_id = aws_route_table.app.id
}
```

Two associations, `["app-a"]` and `["app-b"]`; `each.value` is a whole subnet, so `each.value.id` is its ID. And the list of rules, turned into a map keyed by port:

```hcl
resource "aws_vpc_security_group_ingress_rule" "web" {
  for_each = local.ingress_by_port

  security_group_id = aws_security_group.web.id
  description       = each.value.description
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = var.vpc_cidr
}
```

Why turn the list into a map? `for_each` only takes a map or a set of strings. And a key such as `"443"` stays the same when you add or remove other ports, so only that one rule changes (11.8). Part 2 does the same for subnets, route tables and target groups.

## 11.5 dynamic blocks: repeat a nested block

`for_each` repeats a whole **resource**. Some things are **nested blocks** inside one resource, such as `statement` in a policy. A `dynamic` block repeats those:

```hcl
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
```

- `dynamic "statement"` names the block to repeat; `content { ... }` is one copy of it.
- Inside, the loop variable is named after the block: `statement.key` and `statement.value`.
- **The on/off trick:** `for_each = condition ? [1] : []` makes 0 or 1 copies. Part 2 uses it for a test-only IAM statement and a test-only NACL rule.

Use `dynamic` only where you must: a plain block is easier to read.

## 11.6 Conditional resources: count = 0 or 1

```hcl
resource "aws_internet_gateway" "this" {
  count = var.public_access ? 1 : 0

  vpc_id = aws_vpc.this.id
  tags   = { Name = "tf-lab11-igw", Lab = "11-collections" }
}

output "internet_gateway_id" {
  value = var.public_access ? aws_internet_gateway.this[0].id : null
}
```

With `count`, the resource is a **list** of 0 or 1. `aws_internet_gateway.this[0]` fails when the list is empty, so check the switch first. Part 2 turns a whole **module** on and off the same way (the EC2 lab, chapter 24).

## 11.7 The trap: keys must be known at plan time

Terraform must know every `for_each` **key** during `plan`, before anything exists. The values may be unknown, but not the keys. This lab includes a wrong version in `pitfall.tf.off`:

```hcl
resource "aws_route_table_association" "by_id" {
  for_each = toset([for k, s in aws_subnet.this : s.id if startswith(k, "app-")])

  subnet_id      = each.value
  route_table_id = aws_route_table.app.id
}
```

The keys would be **subnet IDs**, which AWS only makes during apply. Before you apply anything, rename it to `pitfall.tf` and run `terraform plan`:

```powershell
Rename-Item pitfall.tf.off pitfall.tf
terraform plan
```

```
Error: Invalid for_each argument

  on pitfall.tf line 4, in resource "aws_route_table_association" "by_id":
   4:   for_each = toset([for k, s in aws_subnet.this : s.id if startswith(k, "app-")])
    ├────────────────
    │ aws_subnet.this is object with 4 attributes

The "for_each" set includes values derived from resource attributes that
cannot be determined until apply, and so Terraform cannot determine the full
set of keys that will identify the instances of this resource.

When working with unknown values in for_each, it's better to use a map value
where the keys are defined statically in your configuration and where only
the values contain apply-time results.
```

The fix is what 11.4 does: keys from your **code** (`"app-a"`), values from AWS (`each.value.id`). Rename it back:

```powershell
Rename-Item pitfall.tf pitfall.tf.off
```

This error is sneaky: once the subnets exist, the IDs are known and the plan works. It only breaks on a **fresh** build, for example a teammate's first `apply`. The course's own Part 2 code had this bug until a rebuild from scratch caught it (chapter 25).

## 11.8 Run the lab

```powershell
terraform apply
```

```
Plan: 12 to add, 0 to change, 0 to destroy.
...
aws_subnet.this["app-b"]: Creation complete after 0s [id=subnet-8d10e845]
aws_subnet.this["db-a"]: Creation complete after 0s [id=subnet-415197b4]
aws_subnet.this["app-a"]: Creation complete after 0s [id=subnet-3de6d17b]
aws_subnet.this["public-a"]: Creation complete after 0s [id=subnet-e1da0d87]
aws_route_table.app: Creation complete after 0s [id=rtb-a4f950f1]
aws_route_table_association.app["app-a"]: Creation complete after 0s [id=rtbassoc-312ff211]
aws_route_table_association.app["app-b"]: Creation complete after 0s [id=rtbassoc-ebf33199]
aws_security_group.web: Creation complete after 1s [id=sg-cccf654e1da7769cc]
aws_vpc_security_group_ingress_rule.web["443"]: Creation complete after 1s [id=sgr-1402f8badaddd8da0]
aws_vpc_security_group_ingress_rule.web["80"]: Creation complete after 1s [id=sgr-c18adfc79a6dcc1b3]
Apply complete! Resources: 12 added, 0 changed, 0 destroyed.

Outputs:

app_subnet_ids = [
  "subnet-3de6d17b",
  "subnet-8d10e845",
]
cidrs_by_tier = { ... }
open_ports = [
  "443",
  "80",
]
policy_statements = [
  "ReadBucket0",
  "ReadBucket1",
]
subnet_ids = {
  "app-a" = "subnet-3de6d17b"
  "app-b" = "subnet-8d10e845"
  "db-a" = "subnet-415197b4"
  "public-a" = "subnet-e1da0d87"
}
```

`internet_gateway_id` is missing: Terraform doesn't print outputs whose value is `null`. The outputs are `for` expressions too: `{ for k, s in aws_subnet.this : k => s.id }` turns the subnets into a name → ID map. Part 2's network module hands its subnets to the rest of the project with exactly this output.

**UI:** **Networking** → VPC `tf-lab11-vpc` with its 4 subnets; security group `tf-lab11-web` with inbound rules 80 and 443. **Parameter Store** → `/tf-lab11/reports-policy`. Read the generated policy:

```powershell
aws ssm get-parameter --name /tf-lab11/reports-policy --query Parameter.Value --output text
```

```
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadBucket0",
      "Effect": "Allow",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::tf-lab11-reports/*"
    },
    {
      "Sid": "ReadBucket1",
      "Effect": "Allow",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::tf-lab11-exports/*"
    }
  ]
}
```

## 11.9 Try it

1. **Flip both switches** (plan only):

   ```powershell
   terraform plan "-var=public_access=true" "-var=allow_delete=true"
   ```

   ```
     # aws_internet_gateway.this[0] will be created
     # aws_ssm_parameter.policy will be updated in-place
   Plan: 1 to add, 1 to change, 0 to destroy.

   Changes to Outputs:
     ~ policy_statements   = [
           # (1 unchanged element hidden)
           "ReadBucket1",
         + "DeleteReports",
       ]
   ```

   The gateway appears as `this[0]`, and the policy gets the optional statement.
2. **Remove one entry from the map:** delete the `"app-b"` line in `terraform.tfvars` and run `terraform plan`:

   ```
     # aws_route_table_association.app["app-b"] will be destroyed
     # (because key ["app-b"] is not in for_each map)
     # aws_subnet.this["app-b"] will be destroyed
     # (because key ["app-b"] is not in for_each map)
   Plan: 0 to add, 0 to change, 2 to destroy.
   ```

   Only `app-b` and its association go. With `count` and a list, removing an item from the middle would shift the others (chapter 4.5). Put the line back.
3. **Add a port:** add `{ port = 8080, description = "Admin" },` to `ingress_rules` and run `terraform plan`:

   ```
     # aws_vpc_security_group_ingress_rule.web["8080"] will be created
   Plan: 1 to add, 0 to change, 0 to destroy.
   ```

   Remove it again.

Clean up:

```powershell
terraform destroy
```

```
Destroy complete! Resources: 12 destroyed.
```

## 11.10 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Invalid for_each argument ... cannot be determined until apply` | The keys come from something made during apply (11.7) | Use a map whose keys are in your code: `{ for k, s in ... : k => s }` |
| `The given "for_each" argument value is unsuitable ... list of string` | `for_each` got a list | Make a set (`toset(...)`) or a map (`{ for ... }`) |
| `Invalid index` on `this[0]` | A `count` resource with count = 0 | Check the switch first: `var.x ? this[0].id : null` |
| `Duplicate object key` | A map `for` expression produced the same key twice | Pick a unique key, or add `...` after the value to group them into lists |
| Removing one item recreates many | The resource uses `count` over a list | Use `for_each` over a map with stable keys |

Next: [Chapter 12: Modules](12-modules.md).
