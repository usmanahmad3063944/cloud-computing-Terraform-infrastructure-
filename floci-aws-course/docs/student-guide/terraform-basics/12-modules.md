# Chapter 12: Modules

Lab folder: `labs/terraform-basics/12-modules` (the root files, plus `modules/queue/` and `modules/topic/`)

## About this lab

**Purpose:** once a piece of infrastructure works, you want to **reuse** it: the same queue setup for orders, e-mails and image workers, the same network for dev and prod. A **module** is a folder of Terraform code with inputs and outputs, which you can call as often as you like with different values. Part 2 builds the todo app from 10 modules (network, security, database, load balancer and others).

**AWS services in this lab**

| Service | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **SQS** | **Simple Queue Service** | A message queue with a dead-letter queue (chapter 7). | The `queue` module makes a queue + DLQ. It is called 4 times. |
| **SNS** | **Simple Notification Service** | Publish once, deliver to every subscriber (chapter 8). | The `topic` module makes a topic that delivers into the orders queue: one module's outputs feed another. |

**What you build:** 4 queue pairs from one module, plus a topic wired to one of them: 11 resources.

**What you'll be able to do by the end:**

- Write a module: inputs (`variable`), resources, outputs (`output`).
- Call it with a `module` block, several times, and with `for_each` and `count`.
- Pass one module's outputs into another module.
- Read module addresses in plans and state, and know what `terraform init` does for modules.

## 12.1 What a module is

**Every folder of `.tf` files is a module.** The folder you run `terraform` in is the **root module**. It can call **child modules** from other folders:

```
labs/terraform-basics/12-modules/      <- the root module: you run terraform here
├── providers.tf  main.tf  variables.tf  outputs.tf
└── modules/
    ├── queue/                         <- a child module
    │   ├── variables.tf               inputs
    │   ├── main.tf                    resources
    │   └── outputs.tf                 outputs
    └── topic/                         <- another child module
```

Think of a module as a **function**: variables are its parameters, outputs are its return values, and everything else inside is private.

## 12.2 Write the module

`modules/queue/variables.tf`, the inputs (chapter 10):

```hcl
# The module's INPUTS. The caller sets them as arguments of its module block.

variable "name" {
  description = "Name of the main queue. The dead-letter queue gets the same name plus -dlq"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.name))
    error_message = "name may contain only lowercase letters, digits and dashes."
  }
}

variable "retention_days" {
  description = "How many days the main queue keeps a message"
  type        = number
  default     = 4
}

variable "max_receive_count" {
  description = "Failed receives before a message moves to the dead-letter queue"
  type        = number
  default     = 3
}

variable "tags" {
  description = "Tags for both queues"
  type        = map(string)
  default     = {}
}
```

`modules/queue/main.tf`, the resources:

```hcl
# Module "queue": a work queue with its own dead-letter queue (DLQ, chapter 7).
# Every caller gets the same, tested setup, and only chooses the values in variables.tf.

resource "aws_sqs_queue" "dlq" {
  name                      = "${var.name}-dlq"
  message_retention_seconds = 14 * 86400 # keep failed messages as long as SQS allows
  tags                      = merge(var.tags, { Role = "dead-letter" })
}

resource "aws_sqs_queue" "main" {
  name                      = var.name
  message_retention_seconds = var.retention_days * 86400
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_receive_count
  })
  tags = merge(var.tags, { Role = "main" })
}
```

`modules/queue/outputs.tf`, what callers may read:

```hcl
# The module's OUTPUTS: the only values the caller can read (module.<name>.<output>).

output "queue_url" {
  description = "URL of the main queue"
  value       = aws_sqs_queue.main.url
}

output "queue_arn" {
  description = "ARN of the main queue"
  value       = aws_sqs_queue.main.arn
}

output "dlq_arn" {
  description = "ARN of the dead-letter queue"
  value       = aws_sqs_queue.dlq.arn
}
```

A child module has **no `provider` block**. It uses the root module's provider, so the safety settings from chapter 6 (Floci endpoints, `allowed_account_ids`) apply inside every module.

## 12.3 Call it

`main.tf` in the root:

```hcl
# The same module, called twice with different values.
module "orders" {
  source = "./modules/queue" # a folder of .tf files

  name           = "tf-lab12-orders" # each argument sets one of the module's variables
  retention_days = 7
  tags           = { Lab = "12-modules", Team = "shop" }
}

module "emails" {
  source = "./modules/queue"

  name = "tf-lab12-emails" # retention_days and max_receive_count keep their defaults
  tags = { Lab = "12-modules", Team = "marketing" }
}

# One module call per key, like for_each on a resource (chapter 11).
module "workers" {
  source   = "./modules/queue"
  for_each = toset(["resize", "thumbnail"])

  name = "tf-lab12-${each.key}"
  tags = { Lab = "12-modules", Team = "media" }
}

# A module switched on and off (count = 0 or 1).
module "audit" {
  source = "./modules/queue"
  count  = var.enable_audit ? 1 : 0

  name = "tf-lab12-audit"
  tags = { Lab = "12-modules", Team = "security" }
}
```

- `module "orders"`: `orders` is **your** name for this call. You refer to it as `module.orders`.
- `source`: where the code is. Here a local folder (`./` = relative to this folder). It can also be a Git URL or a module from the public registry, such as `terraform-aws-modules/sqs/aws` with a `version`.
- Every other argument sets one of the module's **variables**. Variables with a default may be left out; the others are required.
- `for_each` and `count` work on module blocks exactly as on resources (chapter 11).

## 12.4 Wire modules together

```hcl
# Wiring: one module's OUTPUTS become another module's INPUTS.
module "alerts" {
  source = "./modules/topic"

  name      = "tf-lab12-alerts"
  queue_arn = module.orders.queue_arn
  queue_url = module.orders.queue_url
}
```

`module.orders.queue_arn` reads the `queue_arn` **output** of the `orders` call. That reference also tells Terraform the order: the topic's subscription waits for the queue (chapter 4). Part 2 works like this throughout: the network module's subnet IDs go into the security module, its group IDs go into the database module, and so on.

Outputs of the root read module outputs too. A `for_each` module is a **map** of instances, so the same `for` expressions apply:

```hcl
output "worker_queue_urls" {
  value = { for k, m in module.workers : k => m.queue_url }
}

output "audit_queue_url" {
  value = var.enable_audit ? module.audit[0].queue_url : null
}
```

## 12.5 init installs modules

Run `plan` before `init`:

```powershell
cd labs\terraform-basics\12-modules
terraform plan
```

```
Error: Module not installed

  on main.tf line 4:
   4: module "orders" {

This module is not yet installed. Run "terraform init" to install all modules
required by this configuration.
```

```powershell
terraform init
```

```
Initializing the backend...

Initializing modules...
- emails in modules\queue
- workers in modules\queue
- audit in modules\queue
- alerts in modules\topic
- orders in modules\queue

Initializing provider plugins...
```

`init` records every module call (and downloads modules from Git or a registry). Run it again whenever you **add** a `module` block or change a `source`. Editing the files inside a module needs no `init`.

## 12.6 Run the lab

```powershell
terraform apply
```

```
  # module.alerts.aws_sns_topic.this will be created
  # module.alerts.aws_sns_topic_subscription.queue will be created
  # module.alerts.aws_sqs_queue_policy.allow_topic will be created
  # module.emails.aws_sqs_queue.dlq will be created
  # module.emails.aws_sqs_queue.main will be created
  # module.orders.aws_sqs_queue.dlq will be created
  # module.orders.aws_sqs_queue.main will be created
  # module.workers["resize"].aws_sqs_queue.dlq will be created
  # module.workers["resize"].aws_sqs_queue.main will be created
  # module.workers["thumbnail"].aws_sqs_queue.dlq will be created
  # module.workers["thumbnail"].aws_sqs_queue.main will be created

Plan: 11 to add, 0 to change, 0 to destroy.
...
Apply complete! Resources: 11 added, 0 changed, 0 destroyed.

Outputs:

alerts_topic_arn = "arn:aws:sns:us-east-1:000000000000:tf-lab12-alerts"
emails_dlq_arn = "arn:aws:sqs:us-east-1:000000000000:tf-lab12-emails-dlq"
orders_queue_url = "http://floci:4566/000000000000/tf-lab12-orders"
worker_queue_urls = {
  "resize" = "http://floci:4566/000000000000/tf-lab12-resize"
  "thumbnail" = "http://floci:4566/000000000000/tf-lab12-thumbnail"
}
```

**Read the addresses:** `module.workers["resize"].aws_sqs_queue.main` = module call `workers`, instance `"resize"`, resource `aws_sqs_queue.main` inside it. The same resource code made 8 queues with 8 different names. `terraform state list` prints the same addresses.

**UI:** **SQS** → 8 queues, `tf-lab12-*` and their `-dlq` partners. **SNS** → topic `tf-lab12-alerts` with one SQS subscription.

**Prove the wiring:** publish to the topic and read the orders queue:

```powershell
$topic = terraform output -raw alerts_topic_arn
$queue = (terraform output -raw orders_queue_url) -replace "floci:4566", "localhost:4566"
aws sns publish --topic-arn $topic --message "order 42 shipped" --query MessageId --output text
(aws sqs receive-message --queue-url $queue --query "Messages[0].Body" --output text | ConvertFrom-Json).Message
```

```
3f5318bb-8f3a-4c8d-99e4-9d86ef15b34d
order 42 shipped
```

SNS wraps the message in a JSON envelope; `ConvertFrom-Json` unpacks it, and `.Message` is your text. (The message stays in the queue until a consumer deletes it, so it can come back on later receives.)

## 12.7 What callers can't do

**Reach inside a module.** Create a file `bad.tf` with this block and run `terraform plan`:

```hcl
output "x" {
  value = module.orders.aws_sqs_queue.main.url
}
```

```
Error: Unsupported attribute

  on bad.tf line 2, in output "x":
   2:   value = module.orders.aws_sqs_queue.main.url
    ├────────────────
    │ module.orders is object with 3 attributes

This object does not have an attribute named "aws_sqs_queue".
```

`module.orders` has exactly 3 attributes: its 3 outputs. To expose something, the module author adds an output.

**Skip a required input, or give a bad one.** Replace the content of `bad.tf` with `module "bad" { source = "./modules/queue" }`, run `terraform init` and `terraform plan`; then add `name = "Orders_2"` to it and plan again. The module's variable rules protect every caller:

```
Error: Missing required argument

  on bad.tf line 1, in module "bad":
   1: module "bad" {

The argument "name" is required, but no definition was found.
```

```
Error: Invalid value for variable

  on bad.tf line 3, in module "bad":
   3:   name   = "Orders_2"
    ├────────────────
    │ var.name is "Orders_2"

name may contain only lowercase letters, digits and dashes.
```

Delete `bad.tf` and run `terraform init` again.

## 12.8 Try it

1. **Change the module once, change every caller.** In `modules/queue/variables.tf`, change `max_receive_count`'s default from `3` to `5` and run `terraform plan`:

   ```
     # module.emails.aws_sqs_queue.main will be updated in-place
                 ~ maxReceiveCount     = 3 -> 5
     # module.orders.aws_sqs_queue.main will be updated in-place
                 ~ maxReceiveCount     = 3 -> 5
     # module.workers["resize"].aws_sqs_queue.main will be updated in-place
                 ~ maxReceiveCount     = 3 -> 5
     # module.workers["thumbnail"].aws_sqs_queue.main will be updated in-place
                 ~ maxReceiveCount     = 3 -> 5
   Plan: 0 to add, 4 to change, 0 to destroy.
   ```

   One edit, four queues. That's the power of modules, and the reason to review module changes carefully. Change it back.
2. **Switch the audit module on** (plan only):

   ```powershell
   terraform plan "-var=enable_audit=true"
   ```

   ```
     # module.audit[0].aws_sqs_queue.dlq will be created
     # module.audit[0].aws_sqs_queue.main will be created
   Plan: 2 to add, 0 to change, 0 to destroy.
   ```

Clean up:

```powershell
terraform destroy
```

```
Destroy complete! Resources: 11 destroyed.
```

## 12.9 Good module habits

- **One job per module**: "a queue with a DLQ", "the network". Part 2 has `network`, `storage`, `security`, `registry`, `cluster`, `database`, `loadbalancer`, `backend`, `frontend`, `ec2-lab`.
- **Inputs for what differs, defaults for the common case.** Validate inputs; the caller gets a clear error instead of a broken resource.
- **Output what callers need**, nothing more. IDs, ARNs, URLs and names are typical.
- **No provider blocks and no hard-coded environment values inside a module.** The root decides where things go.
- **Pin versions** of modules from Git or a registry (`version = "..."` or `?ref=v1.2.0`), like providers.

## 12.10 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Module not installed` | A new `module` block, no `init` since | `terraform init` |
| `Unsupported argument` in a module block | You set something the module has no variable for | Check the module's `variables.tf` (spelling) |
| `Missing required argument` | A module variable without default wasn't set | Add it to the module block |
| `Unsupported attribute` on `module.x.y` | `y` is not an output of the module | Use an output, or add one to the module |
| A module change replaces resources in every caller | All callers share the module's code | Read the plan; that's expected |

Next: [Chapter 13: Remote state and secrets](13-remote-state.md).
