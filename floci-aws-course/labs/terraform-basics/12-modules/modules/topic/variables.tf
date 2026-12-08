variable "name" {
  description = "Name of the SNS topic"
  type        = string
}

variable "queue_arn" {
  description = "ARN of the SQS queue that receives every message published to the topic"
  type        = string
}

variable "queue_url" {
  description = "URL of the same queue (needed to attach its access policy)"
  type        = string
}
