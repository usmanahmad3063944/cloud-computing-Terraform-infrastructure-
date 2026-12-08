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
