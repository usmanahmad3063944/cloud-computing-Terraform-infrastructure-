# Lab 10: resources that take all their settings from input variables (var.<name>).

locals {
  name = "tf-lab10-${var.environment}" # e.g. tf-lab10-dev

  # The caller's tags, plus two that the code always sets. coalesce() returns the first value that isn't null.
  tags = merge(var.tags, {
    Environment = var.environment
    Owner       = coalesce(var.owner, "nobody")
    Lab         = "10-variables"
  })
}

# UI: SQS
resource "aws_sqs_queue" "orders" {
  name                       = "${local.name}-orders"
  message_retention_seconds  = var.retention_days * 86400    # a number variable in arithmetic
  visibility_timeout_seconds = var.slow_consumers ? 300 : 30 # a bool variable in a condition
  tags                       = local.tags
}

# UI: Parameter Store. A list becomes one comma-separated StringList parameter.
resource "aws_ssm_parameter" "allowed_cidrs" {
  name  = "/${local.name}/allowed-cidrs"
  type  = "StringList"
  value = join(",", var.allowed_cidrs)
  tags  = local.tags
}

# An object's fields are read with a dot: var.alerts.email
resource "aws_ssm_parameter" "alert_email" {
  name  = "/${local.name}/alert-email"
  type  = "String"
  value = var.alerts.email
  tags  = local.tags
}

# The sensitive variable, stored encrypted.
resource "aws_ssm_parameter" "api_key" {
  name  = "/${local.name}/api-key"
  type  = "SecureString"
  value = var.api_key
  tags  = local.tags
}
