# Chapter 7: Locals and outputs

Lab folder: `labs/terraform-basics/07-locals-outputs` (`locals.tf`, `main.tf`, `outputs.tf`, `providers.tf`)

## About this lab

**Purpose:** learn to keep code **DRY** ("Don't Repeat Yourself") with **locals**, and to get values **out** of Terraform with **outputs**, for people, for scripts and later for other Terraform code. The example is a pattern used in real systems: an order queue with a safety net for messages that keep failing.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **SQS** | **Simple Queue Service** | A message queue (see chapter 2). | The main order queue `tf-lab07-dev-orders`. |
| **DLQ** | **Dead-Letter Queue** | A second queue that receives messages the main queue's consumers failed to process too many times (here 3, the `maxReceiveCount`). One broken message then no longer blocks the rest, and you can inspect it later. The link is the main queue's **redrive policy**. | `tf-lab07-dev-orders-dlq`, connected with a redrive policy built by `jsonencode`. An output **precondition** checks that it keeps messages at least as long as the main queue. |
| **SSM Parameter Store** **SecureString** | **Systems Manager** | (See chapter 2.) A `SecureString` parameter is stored **encrypted** with a key from **KMS** (**Key Management Service**). Use it for passwords and tokens. | `/tf-lab07/api-token` holds a fake token, to show that `sensitive` outputs hide values on screen but **not** in the state file. |
| **Tags** | | Key-value labels on resources (see chapter 5). | One set of tags in a local (`common_tags`), merged into every resource. |

**What you build:** an SQS order queue, its dead-letter queue and one encrypted parameter, all named from locals.

**What you'll be able to do by the end:**

- Define values once with `locals` and reuse them for names and tags.
- Write outputs of any type, read them with `terraform output`, `-raw` and `-json`, and use them in PowerShell.
- Explain what `sensitive = true` does and what it doesn't do.
- Add a `precondition` that stops a bad configuration.
- Explain what a dead-letter queue is for.

## 7.1 Locals: named values

```hcl
locals {
  project     = "tf-lab07"
  environment = "dev"
  name_prefix = "${local.project}-${local.environment}"   # "tf-lab07-dev"

  common_tags = {
    Project     = local.project
    Environment = local.environment
    Lab         = "07-locals-outputs"
  }

  max_receive_count = 3
}
```

- You define them in a `locals` block (plural) and read them as `local.<name>` (singular).
- A local is computed once and reused everywhere: change `environment` in one place and every name and tag follows.
- A local can use other locals, resources, data sources and functions.
- Locals are **not inputs**: whoever runs the code can't override them. For values that should change between runs or environments, use input `variable` blocks (lab 08 has one).

Using them:

```hcl
resource "aws_sqs_queue" "orders_dlq" {
  name = "${local.name_prefix}-orders-dlq"                   # tf-lab07-dev-orders-dlq
  tags = merge(local.common_tags, { Role = "dead-letter" })  # common tags + one more
}

resource "aws_sqs_queue" "orders" {
  name = "${local.name_prefix}-orders"
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.orders_dlq.arn
    maxReceiveCount     = local.max_receive_count
  })
  tags = merge(local.common_tags, { Role = "main" })
}
```

`merge()` combines maps; with the same key twice, the last one wins. `jsonencode()` turns a Terraform object into the JSON text that AWS expects.

## 7.2 Outputs: values out of the configuration

```hcl
output "orders_queue_url" {
  description = "Send orders to this queue"
  value       = aws_sqs_queue.orders.url
}
```

Outputs are:

- printed at the end of `terraform apply`,
- stored in the state, so `terraform output` reads them any time later,
- how a **module** hands values to the code that uses it (later topic),
- how scripts get values from Terraform (`-raw` and `-json`, below).

| Argument | Meaning |
|---|---|
| `value` | Any expression: a string, a list, a map, a whole object |
| `description` | Documentation for humans |
| `sensitive = true` | Hide the value on screen |
| `precondition { ... }` | A check that must pass, or apply fails with your message |

This lab's outputs:

```hcl
output "queues" {                            # a map: name -> ARN
  value = {
    (aws_sqs_queue.orders.name)     = aws_sqs_queue.orders.arn
    (aws_sqs_queue.orders_dlq.name) = aws_sqs_queue.orders_dlq.arn
  }
}

output "api_token" {
  value     = aws_ssm_parameter.api_token.value
  sensitive = true
}

output "dlq_retention_days" {
  value = aws_sqs_queue.orders_dlq.message_retention_seconds / 86400
  precondition {
    condition     = aws_sqs_queue.orders_dlq.message_retention_seconds >= aws_sqs_queue.orders.message_retention_seconds
    error_message = "The DLQ must keep messages at least as long as the main queue."
  }
}
```

(The parentheses in `(aws_sqs_queue.orders.name) = ...` make the map key an expression, not the literal text.)

## 7.3 Run the lab

```powershell
cd labs\terraform-basics\07-locals-outputs
terraform init
terraform apply
```

```
api_token = <sensitive>
dlq_retention_days = 14
orders_queue_url = "http://floci:4566/000000000000/tf-lab07-dev-orders"
queues = {
  "tf-lab07-dev-orders" = "arn:aws:sqs:us-east-1:000000000000:tf-lab07-dev-orders"
  "tf-lab07-dev-orders-dlq" = "arn:aws:sqs:us-east-1:000000000000:tf-lab07-dev-orders-dlq"
}
tags_used = {
  "Environment" = "dev"
  "Lab" = "07-locals-outputs"
  "Project" = "tf-lab07"
}
```

**UI:**

- **SQS** → `tf-lab07-dev-orders` and `tf-lab07-dev-orders-dlq`. Click the DLQ: **Retention Period 1209600s** (14 days). The main queue keeps the default 345600s (4 days).
- **Parameter Store** → `/tf-lab07/api-token`, type `SecureString`. Its tags show `Project`, `Environment` and `Lab` from `local.common_tags`, plus the provider's `default_tags`.

**Floci note:** the SQS page shows "No tags returned" and no redrive policy. Both exist; read them with the CLI:

```powershell
aws sqs list-queue-tags --queue-url http://localhost:4566/000000000000/tf-lab07-dev-orders
aws sqs get-queue-attributes --queue-url http://localhost:4566/000000000000/tf-lab07-dev-orders --attribute-names RedrivePolicy
```

The first shows the merged tags (`Role = main`). The second shows the JSON that `jsonencode` built.

## 7.4 Reading outputs later

```powershell
terraform output                         # all outputs
terraform output orders_queue_url        # one output, with quotes
terraform output -raw orders_queue_url   # just the text: good for scripts
terraform output -json queues            # JSON: good for scripts
```

Use an output in PowerShell:

```powershell
$url = terraform output -raw orders_queue_url
$url = $url -replace 'floci:4566', 'localhost:4566'   # Floci note: see chapter 5
aws sqs send-message --queue-url $url --message-body "order 1"
```

**UI:** SQS → `tf-lab07-dev-orders` → the message count is now 1.

## 7.5 Sensitive does not mean secret

```powershell
terraform output                    # the list: api_token = <sensitive>
terraform output api_token          # by name
terraform output -raw api_token     # raw text
```

`terraform output api_token` (asking for it by name) and `-raw` **print the value**. `sensitive = true` only stops it from showing in `plan`, `apply` and the full `terraform output` list. Now search the state file:

```powershell
Select-String -Path terraform.tfstate -Pattern "not-a-real-token-123"
```

It's there, **in plain text**. That is why the state file must be protected (never commit it; on real projects keep it in an encrypted S3 bucket with tight access).

## 7.6 Try it

1. Change `environment = "dev"` to `"test"` in `locals.tf` and run `terraform plan`. Both queues must be **replaced** (an SQS queue can't be renamed), and the tag changes in place. Read the plan, then change it back.
2. Break the precondition: in `main.tf`, change the DLQ's `message_retention_seconds` to `60 * 60 * 24` (1 day, shorter than the main queue's default 4 days). `terraform plan` fails with *The DLQ must keep messages at least as long as the main queue.* Change it back.

Clean up:

```powershell
terraform destroy
```

Next: [Chapter 8: The core commands](08-commands.md).
