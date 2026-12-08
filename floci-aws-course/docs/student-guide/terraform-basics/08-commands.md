# Chapter 8: The core commands

Lab folder: `labs/terraform-basics/08-commands` (an SQS queue, an SSM parameter, an SNS topic, and one input variable `greeting`)

## About this lab

**Purpose:** practise **every core Terraform command** on a small project, including what happens when someone changes your infrastructure **outside** Terraform (**drift**), in the Floci UI or with the CLI. The resources are kept small on purpose so the commands are the focus.

**AWS services in this lab**

| Service | Stands for | What it does | Why we use it here |
|---|---|---|---|
| **SQS** | **Simple Queue Service** | A message queue: one program sends, another receives later (see chapter 2). **Pull** model: the receiver asks for messages. | `tf-lab08-inbox`: you tag it with the CLI to create drift. |
| **SSM Parameter Store** | **Systems Manager** | Stores configuration values (see chapter 2). | `/tf-lab08/greeting`: its value comes from an input variable, and you edit its tags in the **UI** to create drift. |
| **SNS** | **Simple Notification Service** | **Publish/subscribe** messaging: you publish a message to a **topic**, and SNS **pushes** a copy to every subscriber (email, SMS, SQS queues, Lambda functions...). Used for alerts and fan-out. | `tf-lab08-alerts`: rebuilt on purpose with `-replace`. |

**SQS vs SNS in one line:** SQS holds messages until one receiver pulls them. SNS pushes each message to all subscribers right away.

**What you build:** one queue, one parameter and one SNS topic. Then you change them in every way the commands allow.

**What you'll be able to do by the end:**

- Use `fmt`, `validate`, `init`, `plan`, `apply`, `destroy`, `output`, `state` and `console` confidently.
- Read every plan symbol (`+`, `-`, `~`, `-/+`).
- Save a plan, review it and apply exactly that plan.
- Detect drift, then fix it in the right direction.
- Force a rebuild with `-replace`.

## 8.1 The commands at a glance

| Command | Changes AWS? | Changes state? | Use it to |
|---|---|---|---|
| `terraform fmt` | No | No | Fix the layout of your `.tf` files |
| `terraform init` | No | No | Download providers, set up the folder |
| `terraform validate` | No | No | Check the code for mistakes |
| `terraform plan` | No | No | Preview changes |
| `terraform apply` | **Yes** | **Yes** | Make the changes |
| `terraform destroy` | **Yes** | **Yes** | Delete everything in the state |
| `terraform output` | No | No | Read outputs |
| `terraform state list` / `show` | No | No | Look inside the state |
| `terraform console` | No | No | Try expressions |
| `terraform providers` | No | No | List providers (chapter 5) |

Every command has help: `terraform plan -help`.

**PowerShell note:** put **quotes around any option that has `=` and a value with a dot or comma**, such as `"-out=lab.tfplan"` and `"-replace=aws_sns_topic.alerts"`. Without quotes, PowerShell splits the argument at the dot and Terraform says `Too many command line arguments`.

## 8.2 fmt: tidy the code

```powershell
cd labs\terraform-basics\08-commands
Set-Content scratch.tf 'resource "aws_sqs_queue" "tmp" {
name="x"
    tags = {A="1"}
}'
terraform fmt -check     # lists files that need fixing; exit code 3
terraform fmt            # fixes them
Get-Content scratch.tf
```

```hcl
resource "aws_sqs_queue" "tmp" {
  name = "x"
  tags = { A = "1" }
}
```

`fmt -recursive` also fixes sub-folders. Run `fmt` before every commit.

**Windows note:** `terraform fmt -diff` needs a `diff` program, which Windows doesn't have (`Failed to generate diff`). Use `-check` to see which files need fixing.

## 8.3 init

```powershell
terraform init
```

`init` downloads providers into `.terraform\` and writes `.terraform.lock.hcl`. Run it again after you change `required_providers` or add a module. It is always safe to rerun. `-upgrade` picks newer allowed provider versions (chapter 5).

## 8.4 validate: catch mistakes early

```powershell
Set-Content scratch.tf 'resource "aws_sqs_queue" "tmp" {
  name   = "x"
  colour = "red"
}'
terraform validate
```

```
Error: Unsupported argument
  on scratch.tf line 3, in resource "aws_sqs_queue" "tmp":
   3:   colour = "red"
An argument named "colour" is not expected here.
```

Fix it by deleting the file:

```powershell
Remove-Item scratch.tf
terraform validate          # Success! The configuration is valid.
```

`validate` checks syntax, names and types **without** calling AWS. It needs `init` first: before `init` it fails with `Missing required provider`.

## 8.5 plan: read the symbols

| Symbol | Meaning |
|---|---|
| `+` | create |
| `-` | destroy |
| `~` | update in place (the resource stays, a setting changes) |
| `-/+` | replace: destroy, then create (a setting that can't change in place) |
| `+/-` | replace, creating the new one first (`create_before_destroy`) |
| `<=` | read a data source |

The last line counts them: `Plan: 3 to add, 0 to change, 0 to destroy.`

Useful options:

| Option | Effect |
|---|---|
| `"-out=lab.tfplan"` | Save the plan to a file |
| `-var greeting=hi` | Set an input variable |
| `-destroy` | Preview what `destroy` would do |
| `-refresh-only` | Only compare the state with reality (8.9) |
| `"-replace=ADDRESS"` | Force one resource to be rebuilt (8.10) |
| `-detailed-exitcode` | Exit code 0 = no changes, 2 = changes, 1 = error (for scripts) |

## 8.6 Saved plans: plan -out, show, apply

```powershell
terraform plan "-out=lab.tfplan"
terraform show lab.tfplan          # read the saved plan again
terraform apply lab.tfplan         # apply EXACTLY that plan, no "yes" prompt
```

With a saved plan, `apply` does only what you reviewed. If anything changed since the plan was made, it refuses (`Saved plan is stale`). Teams and CI pipelines work this way.

Outputs:

```
inbox_url = "http://floci:4566/000000000000/tf-lab08-inbox"
topic_arn = "arn:aws:sns:us-east-1:000000000000:tf-lab08-alerts"
```

**UI:** **SQS** → `tf-lab08-inbox`, **SNS** → `tf-lab08-alerts`, **Parameter Store** → `/tf-lab08/greeting`.

## 8.7 Look inside: state, output, console

```powershell
terraform state list
```

```
aws_sns_topic.alerts
aws_sqs_queue.inbox
aws_ssm_parameter.greeting
```

```powershell
terraform state show aws_ssm_parameter.greeting     # every attribute of one resource
terraform output                                    # all outputs
terraform output -raw topic_arn                     # one, as plain text
```

`terraform console` is a calculator that knows your project:

```powershell
terraform console
```

```
> aws_sqs_queue.inbox.arn
"arn:aws:sqs:us-east-1:000000000000:tf-lab08-inbox"
> upper(var.greeting)
"HELLO"
> length(aws_sqs_queue.inbox.name)
14
> exit
```

## 8.8 Change a variable

```powershell
terraform plan -var greeting=hi
```

```
  ~ resource "aws_ssm_parameter" "greeting" {
      ~ value   = (sensitive value)
      ~ version = 1 -> (known after apply)
Plan: 0 to add, 1 to change, 0 to destroy.
```

`~`: an update in place. The parameter stays and gets a new version. (The provider always hides SSM parameter values, even `String` ones.) Don't apply it: the next section needs `hello`.

## 8.9 Drift: someone changed things outside Terraform

**Drift** is when the real resource no longer matches the code. Terraform finds it because `plan` first **refreshes**: it reads every resource from AWS.

Make drift in **two** ways.

**In the UI:** Parameter Store → `/tf-lab08/greeting` → **Edit tags** → change `Lab` from `08-commands` to `edited-in-ui` → **Save**.

**With the CLI:**

```powershell
aws ssm put-parameter --name /tf-lab08/greeting --value "edited in the console" --overwrite
aws sqs tag-queue --queue-url http://localhost:4566/000000000000/tf-lab08-inbox --tags Owner=someone
```

Now:

```powershell
terraform plan
```

```
  ~ resource "aws_sqs_queue" "inbox" {
      ~ tags     = {
          - "Owner" = "someone" -> null
  ~ resource "aws_ssm_parameter" "greeting" {
      ~ tags     = {
          ~ "Lab" = "edited-in-ui" -> "08-commands"
      ~ value    = (sensitive value)
      ~ version  = 2 -> (known after apply)
Plan: 0 to add, 2 to change, 0 to destroy.
```

Terraform wants to put everything back the way the **code** says. You have two choices:

1. **The code is right:** `terraform apply`. The value goes back to `hello`, the UI shows `Lab = 08-commands` again and `Owner` disappears.
2. **The change outside was right:** copy it into the code first (for example add `Owner = "someone"` to the queue's tags), then plan again: no changes.

`terraform plan -refresh-only` shows **only** what changed outside Terraform, and `terraform apply -refresh-only` accepts those changes into the state without touching AWS. (The next normal plan will still want to change things back unless you update the code.)

Choose 1 now:

```powershell
terraform apply
aws ssm get-parameter --name /tf-lab08/greeting --query Parameter.Value     # "hello"
```

**UI:** refresh Parameter Store: `Lab` is `08-commands` again.

## 8.10 Force a rebuild: -replace

Sometimes a resource is broken in a way Terraform can't see. Rebuild just that one:

```powershell
terraform plan "-replace=aws_sns_topic.alerts"
```

```
  # aws_sns_topic.alerts will be replaced, as requested
-/+ resource "aws_sns_topic" "alerts" {
Plan: 1 to add, 0 to change, 1 to destroy.
```

```powershell
terraform apply "-replace=aws_sns_topic.alerts"
```

```
aws_sns_topic.alerts: Destroying...
aws_sns_topic.alerts: Destruction complete after 0s
aws_sns_topic.alerts: Creating...
aws_sns_topic.alerts: Creation complete after 1s
```

(`-replace` replaced the old `terraform taint` command.)

## 8.11 destroy

Preview first, then destroy:

```powershell
terraform plan -destroy        # Plan: 0 to add, 0 to change, 3 to destroy.
terraform destroy              # asks for "yes"
terraform state list           # empty
```

**UI:** refresh SQS, SNS and Parameter Store: all three are gone.

`destroy` deletes only what is **in this folder's state**. Things made by hand, by the CLI, or by another folder are never touched.

## 8.12 Cheat sheet

```powershell
terraform fmt -recursive
terraform init
terraform validate
terraform plan "-out=lab.tfplan"
terraform show lab.tfplan
terraform apply lab.tfplan
terraform output -raw <name>
terraform state list
terraform state show <address>
terraform plan -refresh-only
terraform apply "-replace=<address>"
terraform plan -destroy
terraform destroy
```

Next: [Chapter 9: What Floci and the Floci UI cannot show (yet)](09-floci-limitations.md).
