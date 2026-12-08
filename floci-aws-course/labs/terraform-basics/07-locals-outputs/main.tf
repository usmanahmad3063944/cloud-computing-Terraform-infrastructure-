# main.tf: an order queue with a dead-letter queue (DLQ). UI: SQS (2 queues)

resource "aws_sqs_queue" "orders_dlq" {
  name                      = "${local.name_prefix}-orders-dlq"
  message_retention_seconds = 60 * 60 * 24 * 14 # 14 days, the maximum
  tags                      = merge(local.common_tags, { Role = "dead-letter" })
}

resource "aws_sqs_queue" "orders" {
  name = "${local.name_prefix}-orders"

  # After 3 failed receives, SQS moves the message to the DLQ.
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.orders_dlq.arn
    maxReceiveCount     = local.max_receive_count
  })

  # merge(): common tags + one extra tag
  tags = merge(local.common_tags, { Role = "main" })
}

# A value we treat as secret. UI: Parameter Store
resource "aws_ssm_parameter" "api_token" {
  name  = "/${local.project}/api-token"
  type  = "SecureString"
  value = "not-a-real-token-123"
  tags  = local.common_tags
}
