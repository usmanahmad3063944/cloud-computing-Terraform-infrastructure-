# The module's OUTPUTS: the only values the caller can read (module.<name>.<output>).

output "queue_url" {
  description = "URL of the main queue"
  value       = aws_sqs_queue.main.url
}

output "queue_arn" {
  description = "ARN of the main queue"
  value       = aws_sqs_queue.main.arn
}

output "dlq_arn" {
  description = "ARN of the dead-letter queue"
  value       = aws_sqs_queue.dlq.arn
}
