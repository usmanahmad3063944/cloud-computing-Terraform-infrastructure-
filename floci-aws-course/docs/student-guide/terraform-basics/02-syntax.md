# Chapter 2: Terraform syntax (HCL)

Lab folder: `labs/terraform-basics/02-syntax` (`main.tf` holds the examples, `providers.tf` holds the settings)

## About this lab

**Purpose:** learn the Terraform language (HCL) by writing real resources. Each resource in `main.tf` shows one or two syntax features (types, strings, functions, lists, conditionals, nested blocks). We use three new services so you also meet more of AWS.

**AWS services in this lab**

| Service | Stands for | What it does | Why we use it here |
|---|---|---|---|
| **SQS** | **Simple Queue Service** | A **message queue**. One program puts messages in, another takes them out later, so the two don't have to run at the same time. Example: a web shop puts "new order" messages in a queue and a worker processes them. | A queue has number, bool and map settings: good for practising **value types**. |
| **SSM Parameter Store** | **SSM** = **Systems Manager** (the old name was "Simple Systems Manager") | A key-value store for **configuration**: settings, feature flags, connection strings and (encrypted) secrets, stored under path-like names such as `/tf-lab02/greeting`. Apps read their settings from it instead of from hard-coded files. | A parameter's value is a string, so it's ideal for practising **strings, functions, lists, `jsonencode` and conditionals**. |
| **DynamoDB** | (a product name, not an abbreviation) | A **NoSQL database**: tables of items, found by a **partition key** (here `player`) and an optional **sort key** (here `game`). No servers to manage, and you pay per request. | A table's key definitions are **nested blocks**, a syntax feature you need to recognise. |

**What you build:** one SQS queue, five Parameter Store parameters and one DynamoDB table (all named `tf-lab02-...`).

**What you'll be able to do by the end:**

- Read any Terraform file: blocks, labels, arguments, nested blocks.
- Use references (`aws_sqs_queue.orders.name`) and see how they set the order in which Terraform creates things.
- Use strings, functions, `for` expressions and conditionals.
- Tell what queues, parameters and NoSQL tables are used for.

Terraform files are written in **HCL** (HashiCorp Configuration Language). It has only a few building blocks.

## 2.1 Blocks, labels and arguments

```hcl
resource "aws_sqs_queue" "orders" {     # <- a BLOCK
  name          = "tf-lab02-orders"     # <- an ARGUMENT: name = value
  delay_seconds = 0
}
```

| Part | In the example | Meaning |
|---|---|---|
| Block type | `resource` | What kind of block. Others: `terraform`, `provider`, `data`, `variable`, `locals`, `output`, `module` |
| Labels | `"aws_sqs_queue"` `"orders"` | A resource has two: the **resource type** (from the provider) and a **local name** that you choose |
| Body | `{ ... }` | The arguments and nested blocks |
| Argument | `name = "tf-lab02-orders"` | A setting. The left side is fixed by the resource type; the right side is any expression |

The **address** of this resource is `aws_sqs_queue.orders`. You use it to refer to the resource elsewhere.

The local name (`orders`) exists only inside Terraform. The real AWS name is the `name` argument.

## 2.2 Value types

```hcl
resource "aws_sqs_queue" "orders" {
  name                       = "tf-lab02-orders" # string
  delay_seconds              = 0                 # number
  visibility_timeout_seconds = 30                # number
  message_retention_seconds  = 60 * 60 * 24      # arithmetic: 86400
  fifo_queue                 = false             # bool: true or false

  tags = {                                       # map: { key = value }
    Lab     = "02-syntax"
    Feature = "types"
  }
}
```

| Type | Example |
|---|---|
| string | `"hello"` |
| number | `30`, `1.5`, `60 * 60` |
| bool | `true`, `false` |
| list | `["red", "green", "blue"]` (ordered; read with `[0]`) |
| map / object | `{ Lab = "02-syntax", Owner = "me" }` |
| null | `null` means "not set": the provider uses its default |

## 2.3 Comments

```hcl
# a one-line comment (the usual style)
// also a one-line comment
/* a comment over
   several lines */
```

## 2.4 References: using one value in another

```hcl
value = "Hello from ${upper("terraform")}, queue ${aws_sqs_queue.orders.name}"
```

`aws_sqs_queue.orders.name` means "the `name` attribute of the resource `aws_sqs_queue.orders`". The pattern is `<resource type>.<local name>.<attribute>`.

A reference does two things:

1. It passes a value.
2. It tells Terraform about a **dependency**: the queue must exist before this parameter. You will see this in the apply output: the parameter waits for the queue.

Each resource type's page in the provider docs lists its **arguments** (what you set) and **attributes** (what you can read, such as `arn` or `url`).

## 2.5 Strings

```hcl
"plain string"
"interpolation: ${aws_sqs_queue.orders.name}"   # insert a value
"function: ${upper("terraform")}"               # insert a function result

description = <<-EOT
  A heredoc: a multi-line string.
  "<<-" removes the indentation.
EOT
```

## 2.6 Functions

Terraform has built-in functions (you cannot write your own). Some used in the labs:

| Function | Example | Result |
|---|---|---|
| `upper` | `upper("terraform")` | `"TERRAFORM"` |
| `join` | `join(",", ["red", "green"])` | `"red,green"` |
| `length` | `length(["a", "b", "c"])` | `3` |
| `jsonencode` | `jsonencode({ retries = 3 })` | `"{\"retries\":3}"` |
| `merge` | `merge({ a = 1 }, { b = 2 })` | `{ a = 1, b = 2 }` |
| `toset` | `toset(["a", "b", "a"])` | a set: `["a", "b"]` |

Try any function in `terraform console` (chapter 8): type `upper("hi")`, press Enter, and type `exit` to leave.

## 2.7 Expressions

```hcl
# for expression: build a new list from a list
[for c in ["red", "green", "blue"] : upper(c)]          # ["RED", "GREEN", "BLUE"]

# conditional: condition ? value_if_true : value_if_false
length(["a", "b", "c"]) == 3 ? "three items" : "something else"
```

Operators: `+ - * / %`, `== !=`, `< <= > >=`, `&& || !`.

## 2.8 Nested blocks

Some settings are **blocks inside a block**, written without `=`. Some can repeat:

```hcl
resource "aws_dynamodb_table" "scores" {
  name         = "tf-lab02-scores"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "player"
  range_key    = "game"

  attribute {          # nested block
    name = "player"
    type = "S"
  }

  attribute {          # the same block again
    name = "game"
    type = "S"
  }
}
```

Argument (`tags = { ... }`, with `=`) vs nested block (`attribute { ... }`, no `=`): the resource's docs say which one each setting is.

## 2.9 Run the lab

```powershell
cd labs\terraform-basics\02-syntax
terraform init
terraform apply
```

Watch the order in the output: the four independent parameters and the table start at once (Terraform works in parallel). `aws_ssm_parameter.greeting` starts only after the queue is done, because it references the queue.

**Floci note:** creating an SQS queue takes about 25 seconds (`Still creating... [00m20s elapsed]`). The AWS provider waits until the queue's settings read back correctly; with Floci this wait always runs to its end. On real AWS it is usually quicker.

**UI:**

- **SQS** → `tf-lab02-orders`. Its details show the delay, visibility timeout and retention you set.
- **Parameter Store** → the five `/tf-lab02/...` parameters, with their types (`String`, `StringList`). The **Description** column of `/tf-lab02/greeting` shows the heredoc text. The UI never shows parameter **values**; read one with the CLI: `aws ssm get-parameter --name /tf-lab02/greeting --query Parameter.Value`.
- **DynamoDB** → `tf-lab02-scores`.

**Try it:**

1. Add `"yellow"` to the list in `loud_colors`. `terraform plan` shows `~` (update) with the new value. Apply it and check with `aws ssm get-parameter --name /tf-lab02/loud-colors`.
2. Make a typo: change `fifo_queue = false` to `fifo_queue = "nope"`. `terraform plan` fails before touching anything. Read the error, then undo the change.

Clean up:

```powershell
terraform destroy
```

Next: [Chapter 3: File structure and the terraform block](03-file-structure.md).
