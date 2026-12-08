output "queue_name" {
  value = aws_sqs_queue.orders.name
}

output "retention_seconds" {
  value = aws_sqs_queue.orders.message_retention_seconds
}

output "visibility_timeout" {
  value = aws_sqs_queue.orders.visibility_timeout_seconds
}

output "alert_threshold" {
  value = var.alerts.threshold
}

output "tags" {
  value = local.tags
}
