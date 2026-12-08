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
