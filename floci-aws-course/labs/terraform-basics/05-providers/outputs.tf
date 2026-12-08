output "east_queue_url" {
  value = aws_sqs_queue.east.url
}

output "west_queue_url" {
  value = aws_sqs_queue.west.url
}

output "regions" {
  value = [data.aws_region.east.region, data.aws_region.west.region]
}

output "west_queue_tags" {
  # tags_all = your tags + the provider's default_tags
  value = aws_sqs_queue.west.tags_all
}
