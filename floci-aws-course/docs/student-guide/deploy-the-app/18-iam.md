# Chapter 18: IAM roles for the containers

Your folder: `labs/todo-app` → new module `modules/security` (IAM part)

## About this lab

**Purpose:** on AWS, code never carries long-term access keys. A running container gets short-lived credentials from an **IAM role**, and the role's **policies** say exactly what it may do. Here you create the two roles every ECS task uses, with **least privilege**, and then *become* one of them to watch allow and deny happen.

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **IAM** | **Identity and Access Management** | Users, roles and policies: who may do what. | Two roles for the app's containers. |
| **Role** | | An identity with permissions but **no password or keys**. Someone (a person, or an AWS service like ECS) *assumes* it and gets temporary credentials. | `todo-ecs-task-execution` and `todo-backend-task`. |
| **Trust policy** | | Says **who** may assume the role. | Only `ecs-tasks.amazonaws.com` (plus your own account, for testing). |
| **Permission policy** | | Says **what** the role may do: actions (`s3:PutObject`) on resources (an ARN). Everything not allowed is denied. | One managed policy and two inline policies. |
| **STS** | **Security Token Service** | Hands out the temporary credentials when a role is assumed (`AssumeRole`). | The script `use-role.ps1` calls it so you can act as the role. |
| **Least privilege** | | Give each identity only the permissions it needs, on only the resources it needs. | The backend may touch **one** bucket, not all of S3. |

**What you build:** 2 roles, 1 managed-policy attachment and 2 inline policies (5 resources).

**What you'll be able to do by the end:**

- Explain the difference between the ECS **task execution role** and the **task role**.
- Write trust and permission policies with `aws_iam_policy_document`.
- Build ARNs from data sources instead of typing account IDs.
- Assume a role from the CLI and prove that its policy allows and denies what it should.

## 18.1 Two roles per task

Students mix these two up all the time. ECS uses **both**:

| | Task **execution** role | Task role |
|---|---|---|
| Used by | **ECS itself**, before and around your container | **Your code**, while it runs |
| For | Pull the image from ECR, write logs to CloudWatch, read secrets for environment variables | The app's own AWS calls: the backend saving files to S3 |
| Ours | `todo-ecs-task-execution` (all tasks share it) | `todo-backend-task` (only the backend has one: the frontend and the database make no AWS calls) |

```
ECS ──assumes──▶ todo-ecs-task-execution ──▶ ECR pull, CloudWatch Logs, SSM /todo/* (secrets)
backend code ──assumes──▶ todo-backend-task ──▶ S3 todo-attachments/*, SSM /todo/*
```

## 18.2 The module

```powershell
New-Item -ItemType Directory ..\..\modules\security -Force | Out-Null
```

**New file** `modules/security/variables.tf`:

```hcl
# Inputs for the security module (IAM roles now, security groups in chapter 19).

variable "name" {
  description = "Prefix for role and security group names"
  type        = string
}

variable "attachments_bucket_arn" {
  description = "ARN of the attachments bucket the backend may read and write (from the storage module)"
  type        = string
}

variable "allow_role_testing" {
  description = "LAB ONLY: let identities in this account assume the task roles, to test their permissions with the CLI"
  type        = bool
  default     = false
}

variable "ssm_parameter_prefix" {
  description = "SSM Parameter Store path the app's settings live under, with leading and trailing slash"
  type        = string
  default     = "/todo/"

  validation {
    condition     = startswith(var.ssm_parameter_prefix, "/") && endswith(var.ssm_parameter_prefix, "/")
    error_message = "The prefix must start and end with \"/\", e.g. \"/todo/\"."
  }
}
```

**New file** `modules/security/iam.tf`:

```hcl
# IAM roles for the ECS tasks.
# ECS uses TWO roles per task:
#   1. Task EXECUTION role: used by ECS itself BEFORE your code runs: pull the image from ECR,
#      create the log stream, read the secrets that go into environment variables.
#   2. Task role: used by YOUR CODE while it runs, e.g. the backend uploading a file to S3.
# Least privilege: each role gets only the actions it needs, only on the resources it needs.

# Who is running Terraform: gives us the account ID for ARNs, instead of typing 000000000000.
data "aws_caller_identity" "current" {}
# The current region (us-east-1), also used in ARNs.
data "aws_region" "current" {}

locals {
  # ARN pattern of our SSM parameters, e.g. arn:aws:ssm:us-east-1:000000000000:parameter/todo/*
  ssm_parameters_arn = "arn:aws:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter${var.ssm_parameter_prefix}*"
}

# Trust policy shared by both roles: only the ECS tasks service may "become" (assume) them.
# A trust policy answers WHO can use the role; the permission policies answer WHAT the role can do.
data "aws_iam_policy_document" "ecs_tasks_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }

  # LAB ONLY (var.allow_role_testing): also let identities in our own account assume the role, so
  # you can run `aws sts assume-role` and try calls AS the task role, seeing allow and deny live.
  # Leave this off in production: there, only ECS should ever use a task role.
  dynamic "statement" {
    for_each = var.allow_role_testing ? [1] : []
    content {
      sid     = "LabRoleTesting"
      actions = ["sts:AssumeRole"]
      principals {
        type        = "AWS"
        identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
      }
    }
  }
}

# ---------------------------------------------------------------- 1. Task execution role
resource "aws_iam_role" "task_execution" {
  name               = "${var.name}-ecs-task-execution"
  description        = "Used by ECS to pull images, write logs and read secrets for ${var.name} tasks"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

# AWS's own managed policy for this job: ECR pull (GetAuthorizationToken, BatchGetImage, ...)
# and CloudWatch Logs (CreateLogStream, PutLogEvents). AWS maintains it, so we don't copy it.
resource "aws_iam_role_policy_attachment" "task_execution_managed" {
  role       = aws_iam_role.task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Extra permission: read our SSM parameters, so ECS can inject the DB password as a secret (chapter 21).
data "aws_iam_policy_document" "task_execution_secrets" {
  statement {
    sid       = "ReadAppSecrets"
    actions   = ["ssm:GetParameters"]
    resources = [local.ssm_parameters_arn]
  }
}

resource "aws_iam_role_policy" "task_execution_secrets" {
  name   = "read-app-secrets"
  role   = aws_iam_role.task_execution.id
  policy = data.aws_iam_policy_document.task_execution_secrets.json
}

# ---------------------------------------------------------------- 2. Backend task role
resource "aws_iam_role" "backend_task" {
  name               = "${var.name}-backend-task"
  description        = "Used by the ${var.name} backend code: attachments in S3, settings in SSM"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

data "aws_iam_policy_document" "backend_task" {
  # Read, write and delete attachment FILES. Note the "/*": these actions act on objects.
  statement {
    sid       = "AttachmentObjects"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.attachments_bucket_arn}/*"]
  }

  # List the bucket. This action acts on the BUCKET itself, so its ARN has no "/*".
  statement {
    sid       = "AttachmentBucketList"
    actions   = ["s3:ListBucket"]
    resources = [var.attachments_bucket_arn]
  }

  # Read app settings under /todo/.
  statement {
    sid       = "ReadAppSettings"
    actions   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
    resources = [local.ssm_parameters_arn]
  }
  # Everything else (other buckets, DeleteBucket, other parameters, ...) is denied by default.
}

resource "aws_iam_role_policy" "backend_task" {
  name   = "backend-least-privilege"
  role   = aws_iam_role.backend_task.id
  policy = data.aws_iam_policy_document.backend_task.json
}
```

Points to notice:

- **`data "aws_iam_policy_document"`** writes the policy JSON for you from HCL blocks. Terraform checks the structure, and you can use references and `dynamic` blocks. Its `.json` attribute is the finished text.
- **Managed vs inline:** a *managed* policy is a separate object you attach (AWS writes and updates `AmazonECSTaskExecutionRolePolicy`). An *inline* policy (`aws_iam_role_policy`) lives inside one role.
- **Bucket vs objects:** `s3:ListBucket` acts on `arn:aws:s3:::todo-attachments`; `s3:GetObject` acts on `arn:aws:s3:::todo-attachments/*`. Mixing them up is the most common S3 policy bug.

**New file** `modules/security/outputs.tf`:

```hcl
# Role ARNs the ECS task definitions need (chapters 21-23).

output "task_execution_role_arn" {
  description = "ARN of the ECS task execution role (executionRoleArn in task definitions)"
  value       = aws_iam_role.task_execution.arn
}

output "backend_task_role_arn" {
  description = "ARN of the backend task role (taskRoleArn in the backend task definition)"
  value       = aws_iam_role.backend_task.arn
}
```

**Add to** `envs/local/main.tf`:

```hcl
# Chapter 18: IAM roles for the ECS tasks. (Chapter 19 adds the security groups to this module.)
module "security" {
  source = "../../modules/security"

  name                   = var.name
  attachments_bucket_arn = module.storage.bucket_arn
  # Classroom: allow `aws sts assume-role` on the task roles so you can test them.
  allow_role_testing = true
}
```

`attachments_bucket_arn = module.storage.bucket_arn` connects two modules: the storage module's output becomes the security module's input. Terraform therefore creates the bucket first.

**Add to** `envs/local/outputs.tf`:

```hcl
output "task_execution_role_arn" {
  description = "ECS task execution role"
  value       = module.security.task_execution_role_arn
}

output "backend_task_role_arn" {
  description = "Backend ECS task role"
  value       = module.security.backend_task_role_arn
}
```

## 18.3 Run it

```powershell
terraform init
terraform apply
```

```
  # module.security.aws_iam_role.backend_task will be created
  # module.security.aws_iam_role.task_execution will be created
  # module.security.aws_iam_role_policy.backend_task will be created
  # module.security.aws_iam_role_policy.task_execution_secrets will be created
  # module.security.aws_iam_role_policy_attachment.task_execution_managed will be created
...
Apply complete! Resources: 5 added, 0 changed, 0 destroyed.

Outputs:
...
backend_task_role_arn = "arn:aws:iam::000000000000:role/todo-backend-task"
task_execution_role_arn = "arn:aws:iam::000000000000:role/todo-ecs-task-execution"
```

**UI:** **Identity** → **Roles** → `todo-backend-task`. The **JSON** tab shows the trust policy with both statements. (The UI doesn't show inline policies, chapter 9. Use `aws iam get-role-policy --role-name todo-backend-task --policy-name backend-least-privilege`.)

## 18.4 Become the role

`scripts\use-role.ps1` calls `aws sts assume-role` and puts the temporary credentials in this window, so every following AWS CLI command runs **as the role**. Run it from the repository root (note the dot and space at the start):

```powershell
cd ..\..\..\..                       # the repository root
. .\scripts\use-role.ps1 todo-backend-task
aws sts get-caller-identity --query Arn --output text
```

```
You are now acting as role todo-backend-task until 2026-11-28T22:20:17.829000+00:00. Undo with: . .\scripts\use-role.ps1 -Reset
arn:aws:sts::000000000000:assumed-role/todo-backend-task/student-test
```

Now try what the backend should and shouldn't be able to do:

```powershell
Set-Content $env:TEMP\a.txt "from the backend role"
aws s3 cp $env:TEMP\a.txt s3://todo-attachments/role-test.txt     # the backend's own bucket
aws s3 ls s3://todo-attachments
aws s3 ls s3://floci-course-tfstate                                 # someone else's bucket
aws ec2 describe-vpcs                                               # nothing to do with S3
```

```
upload: C:\Users\you\AppData\Local\Temp\a.txt to s3://todo-attachments/role-test.txt
2026-11-29 02:20:23         23 role-test.txt
aws: [ERROR]: An error occurred (AccessDenied) when calling the ListObjectsV2 operation: User is not authorized to perform: s3:ListBucket
aws: [ERROR]: An error occurred (UnauthorizedOperation) when calling the DescribeVpcs operation: You are not authorized to perform this operation. User is not authorized to perform: ec2:DescribeVpcs
```

The first two are allowed by the policy you wrote. The last two are **denied**: nothing allows them, so the default answer is no.

Go back to your normal identity (the account root):

```powershell
. .\scripts\use-role.ps1 -Reset
```

## 18.5 Try it: break it, and let Terraform repair it

Someone deletes the role's policy by hand (a classic mistake):

```powershell
aws iam delete-role-policy --role-name todo-backend-task --policy-name backend-least-privilege
. .\scripts\use-role.ps1 todo-backend-task
aws s3 cp $env:TEMP\a.txt s3://todo-attachments/role-test.txt
. .\scripts\use-role.ps1 -Reset
```

```
upload failed: C:\Users\you\AppData\Local\Temp\a.txt to s3://todo-attachments/role-test.txt An error occurred (AccessDenied) when calling the PutObject operation: User is not authorized to perform: s3:PutObject
```

The backend can no longer save files. Terraform notices the difference between code and reality (drift, chapter 8):

```powershell
cd labs\todo-app\envs\local
terraform plan
```

```
  # module.security.aws_iam_role_policy.backend_task will be created
  + resource "aws_iam_role_policy" "backend_task" {
      + name        = "backend-least-privilege"
      + policy      = jsonencode(
            {
              + Statement = [
                  + {
                      + Action   = [
                          + "s3:PutObject",
                          + "s3:GetObject",
                          + "s3:DeleteObject",
                        ]
                      + Effect   = "Allow"
                      + Resource = "arn:aws:s3:::todo-attachments/*"
                      + Sid      = "AttachmentObjects"
                    },
                  ...
                ]
              + Version   = "2012-10-17"
            }
        )
      + role        = "todo-backend-task"
    }

Plan: 1 to add, 0 to change, 0 to destroy.
```

`terraform apply` puts the policy back, and the upload works again. Then remove the test file: `aws s3 rm s3://todo-attachments/role-test.txt`.

**Floci notes:**

- Floci checks IAM policies only because the course turns it on (`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED`). The `test` key is the account root and is always allowed.
- On Floci 2.5.0 the running containers do **not** receive their task role's credentials (with the security-group firewall on). The app still works, because Floci gives it the root `test` key, but the role isn't what limits it. On real AWS it is. That is why you test the role from the CLI here.

## 18.6 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `Could not assume ... not authorized to perform: sts:AssumeRole` | The trust policy doesn't allow you | `allow_role_testing = true` in the module block, then `terraform apply` |
| Every command is denied, even after the test | The window still acts as the role | `. .\scripts\use-role.ps1 -Reset` |
| `MalformedPolicyDocument` | A typo in an action or ARN | Compare with the code above; `aws_iam_policy_document` catches most structure errors at plan time |

Next: [Chapter 19: Security groups](19-security-groups.md).
