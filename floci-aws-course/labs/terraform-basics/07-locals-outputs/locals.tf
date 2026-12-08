# locals.tf: named values you compute ONCE and reuse. Not inputs: users cannot change them.
locals {
  project     = "tf-lab07"
  environment = "dev"

  # Build a name prefix from other locals.
  name_prefix = "${local.project}-${local.environment}"

  # Tags every resource in this lab should carry.
  common_tags = {
    Project     = local.project
    Environment = local.environment
    Lab         = "07-locals-outputs"
  }

  # How many times a message may fail before it moves to the dead-letter queue.
  max_receive_count = 3
}
