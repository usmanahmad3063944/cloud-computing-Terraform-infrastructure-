output "orders_queue_url" {
  value = module.orders.queue_url
}

output "emails_dlq_arn" {
  value = module.emails.dlq_arn
}

# A for_each module is a map of module instances: name => its outputs.
output "worker_queue_urls" {
  value = { for k, m in module.workers : k => m.queue_url }
}

output "audit_queue_url" {
  value = var.enable_audit ? module.audit[0].queue_url : null
}

output "alerts_topic_arn" {
  value = module.alerts.topic_arn
}
