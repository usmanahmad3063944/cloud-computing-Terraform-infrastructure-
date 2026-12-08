# outputs.tf: values Terraform prints after apply and stores in state.

output "orders_queue_url" {
  description = "Send orders to this queue"
  value       = aws_sqs_queue.orders.url
}

# An output can be a whole map (or list, or object).
output "queues" {
  description = "Both queues, name -> ARN"
  value = {
    (aws_sqs_queue.orders.name)     = aws_sqs_queue.orders.arn
    (aws_sqs_queue.orders_dlq.name) = aws_sqs_queue.orders_dlq.arn
  }
}

output "tags_used" {
  value = local.common_tags
}

# sensitive = true: hidden in plan/apply output. NOTE: still stored in plain text in the state file.
output "api_token" {
  description = "The API token (hidden on screen)"
  value       = aws_ssm_parameter.api_token.value
  sensitive   = true
}

# precondition: a check that must be true, or apply fails with your message.
output "dlq_retention_days" {
  value = aws_sqs_queue.orders_dlq.message_retention_seconds / 86400

  precondition {
    condition     = aws_sqs_queue.orders_dlq.message_retention_seconds >= aws_sqs_queue.orders.message_retention_seconds
    error_message = "The DLQ must keep messages at least as long as the main queue."
  }
}
