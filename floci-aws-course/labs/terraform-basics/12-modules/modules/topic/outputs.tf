output "topic_arn" {
  description = "ARN of the topic: publish here"
  value       = aws_sns_topic.this.arn
}
