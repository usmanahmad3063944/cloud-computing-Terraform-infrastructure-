# outputs.tf: show what the data sources found and what was created.
output "account_id" {
  value = data.aws_caller_identity.current.account_id
}

output "region" {
  value = data.aws_region.current.region
}

output "availability_zones" {
  value = data.aws_availability_zones.available.names
}

output "default_vpc" {
  value = {
    id         = data.aws_vpc.default.id
    cidr_block = data.aws_vpc.default.cidr_block
    subnets    = length(data.aws_subnets.default.ids)
  }
}

output "al2023_ami_id" {
  # The provider marks SSM values as sensitive; this one is public, so we may print it.
  value = nonsensitive(data.aws_ssm_parameter.al2023_ami.insecure_value)
}

output "bucket_made_by_cli_arn" {
  value = data.aws_s3_bucket.made_by_cli.arn
}

output "security_group_id" {
  value = aws_security_group.web.id
}

output "feature_parameters" {
  # for_each resources are a MAP: key -> resource
  value = [for key, p in aws_ssm_parameter.feature : p.name]
}

output "worker_queue_urls" {
  # count resources are a LIST. [*] (splat) takes one attribute from every item.
  value = aws_sqs_queue.worker[*].url
}
