# Lab 12: the ROOT module calls two child modules, several times.

# The same module, called twice with different values.
module "orders" {
  source = "./modules/queue" # a folder of .tf files

  name           = "tf-lab12-orders" # each argument sets one of the module's variables
  retention_days = 7
  tags           = { Lab = "12-modules", Team = "shop" }
}

module "emails" {
  source = "./modules/queue"

  name = "tf-lab12-emails" # retention_days and max_receive_count keep their defaults
  tags = { Lab = "12-modules", Team = "marketing" }
}

# One module call per key, like for_each on a resource (chapter 11).
module "workers" {
  source   = "./modules/queue"
  for_each = toset(["resize", "thumbnail"])

  name = "tf-lab12-${each.key}"
  tags = { Lab = "12-modules", Team = "media" }
}

# A module switched on and off (count = 0 or 1).
module "audit" {
  source = "./modules/queue"
  count  = var.enable_audit ? 1 : 0

  name = "tf-lab12-audit"
  tags = { Lab = "12-modules", Team = "security" }
}

# Wiring: one module's OUTPUTS become another module's INPUTS.
module "alerts" {
  source = "./modules/topic"

  name      = "tf-lab12-alerts"
  queue_arn = module.orders.queue_arn
  queue_url = module.orders.queue_url
}
