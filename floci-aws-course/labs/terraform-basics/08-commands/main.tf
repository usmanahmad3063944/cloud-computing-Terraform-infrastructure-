# Lab 08: a small project to practise every core command on.

variable "greeting" {
  description = "Text stored in the parameter"
  type        = string
  default     = "hello"
}

# UI: SQS
resource "aws_sqs_queue" "inbox" {
  name                       = "tf-lab08-inbox"
  visibility_timeout_seconds = 30
  tags                       = { Lab = "08-commands" }
}

# UI: Parameter Store
resource "aws_ssm_parameter" "greeting" {
  name  = "/tf-lab08/greeting"
  type  = "String"
  value = var.greeting
  tags  = { Lab = "08-commands" }
}

# UI: SNS
resource "aws_sns_topic" "alerts" {
  name = "tf-lab08-alerts"
  tags = { Lab = "08-commands" }
}

output "inbox_url" {
  value = aws_sqs_queue.inbox.url
}

output "topic_arn" {
  value = aws_sns_topic.alerts.arn
}
