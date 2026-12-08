# Chapter 10: Input variables

Lab folder: `labs/terraform-basics/10-variables` (`variables.tf`, `main.tf`, `outputs.tf`, `providers.tf`, `terraform.tfvars`, `test.tfvars`)

## About this lab

**Purpose:** so far every value lived inside the code. Real projects run the **same code** for several environments (dev, test, prod) with **different values**. **Input variables** are the parameters of a configuration: the code declares what it needs, and whoever runs it supplies the values. The todo app in Part 2 has about 30 of them.

**AWS services in this lab**

| Service | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **SQS** | **Simple Queue Service** | A message queue (chapter 2). | `tf-lab10-dev-orders`: its retention and timeout come from variables. |
| **SSM Parameter Store** | **Systems Manager** | Stores settings and secrets (chapter 2). | Three parameters: a list, a field of an object, and a secret. |

**What you build:** one queue and three parameters, all named and configured from variables.

**What you'll be able to do by the end:**

- Declare variables of every type: `string`, `number`, `bool`, `list`, `map`, `object`.
- Give values in `terraform.tfvars`, another `.tfvars` file, `-var`, and environment variables, and know which one wins.
- Write `validation` rules that refuse bad values before anything is built.
- Handle optional values (`null`) and secrets (`sensitive`), and know their limits.

## 10.1 The variable block

```hcl
variable "retention_days" {                      # the name: read it as var.retention_days
  description = "How many days the queue keeps a message (SQS allows 1 to 14)"
  type        = number                           # Terraform refuses values of another type
  default     = 4                                # optional: without a default the value is REQUIRED

  validation {                                   # optional: any number of rules
    condition     = var.retention_days >= 1 && var.retention_days <= 14
    error_message = "retention_days must be between 1 and 14."
  }
}
```

| Argument | What it does |
|---|---|
| `description` | Explains the variable. It shows in errors and docs: always write one. |
| `type` | The kind of value allowed (10.2). |
| `default` | The value when nobody gives one. No default = required. |
| `validation` | A rule the value must pass. `condition` is true or false; `error_message` is what the user sees. |
| `sensitive` | Hides the value in plan and apply output (10.6). |
| `nullable` | Whether `null` is an allowed value (10.5). |

Variables are usually kept in their own file, `variables.tf`. Inside the code you read them as `var.<name>`, just like `local.<name>` for locals (chapter 7).

**Locals vs variables:** a **variable** is an input the caller can set. A **local** is an internal name for a computed value that the caller can't change. This lab uses both: `local.name` is built *from* `var.environment`.

## 10.2 Types

This lab's `variables.tf` declares one of each:

```hcl
variable "environment" {
  description = "Which environment this is: dev, test or prod"
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment must be \"dev\", \"test\" or \"prod\"."
  }
}

variable "slow_consumers" {
  description = "true gives consumers 5 minutes per message instead of 30 seconds"
  type        = bool
  default     = false
}

variable "allowed_cidrs" {
  description = "Networks allowed to call the service, in CIDR notation"
  type        = list(string)

  validation {
    # can() turns "this would be an error" into false. cidrnetmask() fails on anything that isn't a CIDR.
    condition     = alltrue([for c in var.allowed_cidrs : can(cidrnetmask(c))])
    error_message = "Every item in allowed_cidrs must be a CIDR block such as 10.0.0.0/16."
  }
}

variable "tags" {
  description = "Extra tags for every resource"
  type        = map(string)
  default     = {}
}

variable "alerts" {
  description = "Where alerts go, and how many waiting messages trigger one"
  type = object({
    email     = string
    threshold = number
  })
}
```

| Type | Example value | Read it as |
|---|---|---|
| `string` | `"dev"` | `var.environment` |
| `number` | `7` | `var.retention_days * 86400` |
| `bool` | `true` | `var.slow_consumers ? 300 : 30` |
| `list(string)` | `["10.0.0.0/16", "192.168.1.0/24"]` | `var.allowed_cidrs[0]` (by position) |
| `set(string)` | like a list, but no order and no duplicates | only by looping (chapter 11) |
| `map(string)` | `{ Team = "platform" }` (any keys, values all strings) | `var.tags["Team"]` |
| `object({...})` | `{ email = "...", threshold = 100 }` (fixed fields, each its own type) | `var.alerts.email` |

Types combine. Part 2 uses `map(object({ cidr = string, az = string, tier = string }))`: a map of subnets where every value is an object with three fields. Chapter 11 shows how to loop over such a map.

**The validation functions you'll meet in Part 2:**

- `contains(list, value)`: is the value in the list?
- `alltrue(list)`: is every item true? Usually fed by a `for` expression: `[for c in var.allowed_cidrs : ...]` makes a list of true/false, one per item (chapter 11 explains `for`).
- `can(expression)`: true if the expression works, false if it would fail. `can(cidrnetmask(c))` asks "is `c` a valid CIDR?". `can(regex("^[a-z]+$", x))` asks "does `x` match this pattern?".

The checks run during `plan`, **before** anything is created.

## 10.3 Giving values

Variables without a default are **required**. This lab has three (`environment`, `allowed_cidrs`, `alerts`) plus the secret `api_key` (10.6). They get their values from `terraform.tfvars`, which Terraform loads automatically:

```hcl
# Values for this lab's variables. Terraform loads terraform.tfvars automatically.
# Never put secrets here: this file is usually committed. api_key comes from TF_VAR_api_key instead.
environment    = "dev"
retention_days = 7
allowed_cidrs  = ["10.0.0.0/16", "192.168.1.0/24"]

tags = {
  Team       = "platform"
  CostCenter = "1234"
}

alerts = {
  email     = "ops@example.com"
  threshold = 100
}
```

All the ways to give a value. When the same variable is set in several places, **the later row wins**:

| # | Source | Example |
|---|---|---|
| 1 | `default` in the variable block | `default = 4` |
| 2 | Environment variable `TF_VAR_<name>` | `$env:TF_VAR_api_key = "..."` |
| 3 | `terraform.tfvars` (loaded automatically) | `retention_days = 7` |
| 4 | Any `*.auto.tfvars` file (loaded automatically) | `dev.auto.tfvars` |
| 5 | `-var-file=<file>` and `-var=<name>=<value>` on the command line, in the order you type them | `terraform plan "-var=retention_days=10"` |

If a required variable has no value anywhere, Terraform **asks** for it when you run `plan` or `apply`. In scripts and pipelines, add `-input=false` so it fails instead of waiting:

```powershell
cd labs\terraform-basics\10-variables
terraform init
terraform plan -input=false
```

```
Error: No value for required variable

  on variables.tf line 71:
  71: variable "api_key" {

The root module input variable "api_key" is not set, and has no default
value. Use a -var or -var-file command line argument to provide a value for
this variable.
```

## 10.4 Run the lab

Set the secret for **this window only** (10.6 explains why it's not in a file), then apply:

```powershell
$env:TF_VAR_api_key = "not-a-real-key-123"
terraform apply
```

```
  + resource "aws_sqs_queue" "orders" {
      + message_retention_seconds         = 604800
      + name                              = "tf-lab10-dev-orders"
      + tags                              = {
          + "CostCenter"  = "1234"
          + "Environment" = "dev"
          + "Lab"         = "10-variables"
          + "Owner"       = "nobody"
          + "Team"        = "platform"
        }
      + visibility_timeout_seconds        = 30
      ...
  + resource "aws_ssm_parameter" "api_key" {
      + name           = "/tf-lab10-dev/api-key"
      + type           = "SecureString"
      + value          = (sensitive value)
      ...
Plan: 4 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 4 added, 0 changed, 0 destroyed.

Outputs:

alert_threshold = 100
queue_name = "tf-lab10-dev-orders"
retention_seconds = 604800
tags = {
  "CostCenter" = "1234"
  "Environment" = "dev"
  "Lab" = "10-variables"
  "Owner" = "nobody"
  "Team" = "platform"
}
visibility_timeout = 30
```

Follow the values from `terraform.tfvars` into the resources:

- `retention_days = 7` → `7 * 86400` = **604800** seconds.
- `slow_consumers` wasn't set, so its default `false` picked **30** in `var.slow_consumers ? 300 : 30`.
- `environment = "dev"` → `local.name` = `tf-lab10-dev` → every name.
- `tags` were merged with the tags the code always adds (`merge`, chapter 7).

**UI:** **SQS** → `tf-lab10-dev-orders`: retention 604800s. **Parameter Store** → three parameters under `/tf-lab10-dev/`. Check the list with the CLI:

```powershell
aws ssm get-parameter --name /tf-lab10-dev/allowed-cidrs --query Parameter.[Type,Value] --output text
```

```
StringList	10.0.0.0/16,192.168.1.0/24
```

`join(",", var.allowed_cidrs)` turned the list into the comma-separated text a `StringList` parameter holds.

## 10.5 Optional values: null

```hcl
variable "owner" {
  description = "Person responsible for these resources (optional)"
  type        = string
  default     = null
  nullable    = true
}
```

`null` means "no value". An argument set to `null` is treated as if you hadn't written it. To fall back to something else, use `coalesce()`, which returns its first argument that isn't null:

```hcl
Owner = coalesce(var.owner, "nobody")
```

That is why the tag says `Owner = "nobody"`. `nullable = false` would make Terraform refuse `null` (it then uses the default instead). Part 2 uses `default = null` for settings that only exist in some environments, such as `floci_alb_source_cidr`.

## 10.6 Secrets: sensitive variables

```hcl
variable "api_key" {
  description = "Key for an external service (fake, for the lab)"
  type        = string
  sensitive   = true
}
```

- **No default, and not in `terraform.tfvars`:** `.tfvars` files are usually committed to Git. A secret comes from the environment (`TF_VAR_api_key`), from a secrets tool, or from the person running Terraform.
- **`sensitive = true`:** Terraform prints `(sensitive value)` instead of the value in plan and apply. Anything **computed from** a sensitive value is sensitive too.
- **An output can't leak it by accident.** Add this to `outputs.tf` and run `terraform plan`:

  ```hcl
  output "key" {
    value = var.api_key
  }
  ```

  ```
  Error: Output refers to sensitive values

    on leak.tf line 1:
     1: output "key" {

  To reduce the risk of accidentally exporting sensitive data that was intended
  to be only internal, Terraform requires that any root module output
  containing sensitive data be explicitly marked as sensitive, to confirm your
  intent.
  ```

  Remove it again.
- **But it IS in the state file**, in plain text:

  ```powershell
  Select-String -Path terraform.tfstate -Pattern "not-a-real-key-123"
  ```

  ```
  terraform.tfstate:273:"value": "not-a-real-key-123",
  ```

  `sensitive` only hides values on screen (chapter 7.5 showed the same for outputs). Chapter 13 shows the two real answers: a protected state bucket, and keeping secrets out of the state completely.

## 10.7 Change values, see the plan

**One value on the command line** (row 5 of the table wins over `terraform.tfvars`):

```powershell
terraform plan "-var=retention_days=10"
```

```
  ~ resource "aws_sqs_queue" "orders" {
        id                                = "http://floci:4566/000000000000/tf-lab10-dev-orders"
      ~ message_retention_seconds         = 604800 -> 864000
        name                              = "tf-lab10-dev-orders"
        # (19 unchanged attributes hidden)
    }

Plan: 0 to add, 1 to change, 0 to destroy.

Changes to Outputs:
  ~ retention_seconds  = 604800 -> 864000
```

(In PowerShell, put `"-var=..."` in quotes, as for `-replace` in chapter 8.)

**A whole other environment** from a second file. `test.tfvars`:

```hcl
# A second set of values, for a "test" environment. Use it with: terraform plan "-var-file=test.tfvars"
environment    = "test"
retention_days = 14
slow_consumers = true
owner          = "maria"
```

```powershell
terraform plan "-var-file=test.tfvars"
```

```
  # aws_sqs_queue.orders must be replaced
-/+ resource "aws_sqs_queue" "orders" {
      ~ message_retention_seconds         = 604800 -> 1209600
      ~ name                              = "tf-lab10-dev-orders" -> "tf-lab10-test-orders" # forces replacement
      ~ tags                              = {
          ~ "Environment" = "dev" -> "test"
          ~ "Owner"       = "nobody" -> "maria"
            ...
        }
      ~ visibility_timeout_seconds        = 30 -> 300
    }
  ...
Plan: 4 to add, 0 to change, 4 to destroy.
```

`test.tfvars` is read **after** `terraform.tfvars`, so its four values win and the others (`allowed_cidrs`, `tags`, `alerts`) still come from `terraform.tfvars`. Every name contains the environment, so everything would be **replaced**. In real projects each environment has its own state too (chapter 13, Part 2), so dev and test exist side by side instead. Don't apply it.

**Environment variables lose to `terraform.tfvars`:**

```powershell
$env:TF_VAR_retention_days = "3"
terraform plan
Remove-Item Env:TF_VAR_retention_days
```

```
No changes. Your infrastructure matches the configuration.
```

`terraform.tfvars` says 7, and it is row 3, above `TF_VAR_` (row 2). A common surprise.

## 10.8 Bad values are refused

Validation and types protect you **before** anything is created:

```powershell
terraform plan "-var=environment=qa"
```

```
Error: Invalid value for variable

  on variables.tf line 4:
   4: variable "environment" {
    ├────────────────
    │ var.environment is "qa"

environment must be "dev", "test" or "prod".

This was checked by the validation rule at variables.tf:8,3-13.
```

```powershell
terraform plan "-var=retention_days=30"
```

```
Error: Invalid value for variable

  on variables.tf line 15:
  15: variable "retention_days" {
    ├────────────────
    │ var.retention_days is 30

retention_days must be between 1 and 14.
```

```powershell
terraform plan "-var=retention_days=abc"
```

```
Error: Invalid value for input variable

  on variables.tf line 15:
  15: variable "retention_days" {

Unsuitable value for var.retention_days set using -var="retention_days=...":
a number is required.
```

## 10.9 Try it

1. In `terraform.tfvars`, change `"10.0.0.0/16"` to `"10.0.0.0/33"` and run `terraform plan`:

   ```
   Error: Invalid value for variable
       │ var.allowed_cidrs is list of string with 1 element

   Every item in allowed_cidrs must be a CIDR block such as 10.0.0.0/16.
   ```

   Change it back.
2. Remove the `alerts = { ... }` block from `terraform.tfvars` and run `terraform plan -input=false`: *No value for required variable*. Put it back.
3. Open a **new** PowerShell window (after `. .\floci\env.ps1`) and run `terraform plan` without setting `TF_VAR_api_key`: Terraform asks `var.api_key ... Enter a value:`. Type anything, or press Ctrl+C.

Clean up (the secret must still be set, because destroy also reads the variables):

```powershell
terraform destroy
Remove-Item Env:TF_VAR_api_key
```

```
Destroy complete! Resources: 4 destroyed.
```

## 10.10 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `var.api_key Enter a value:` | A required variable has no value | Set it (`$env:TF_VAR_api_key = "..."`) or press Ctrl+C |
| `No value for required variable` | The same, with `-input=false` | The same |
| `Invalid value for variable` | A `validation` rule said no | Read the `error_message`; fix the value |
| `Unsuitable value ... a number is required` | Wrong type | Give a value of the declared type |
| `Value for undeclared variable` | A `.tfvars` file (a warning) or `-var` (an error) sets a name that has no `variable` block | Check the spelling, or declare it |
| My `TF_VAR_` value is ignored | `terraform.tfvars` sets the same variable, and it wins | Change it in the file, or use `-var` |

Next: [Chapter 11: Collections, loops and conditionals](11-collections.md).
