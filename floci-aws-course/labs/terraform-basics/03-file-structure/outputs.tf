# outputs.tf: values printed after apply (and readable with `terraform output`).
output "logs_bucket" {
  description = "Name of the log bucket"
  value       = aws_s3_bucket.logs.bucket
}

output "log_group" {
  description = "Name of the CloudWatch log group"
  value       = aws_cloudwatch_log_group.app.name
}
