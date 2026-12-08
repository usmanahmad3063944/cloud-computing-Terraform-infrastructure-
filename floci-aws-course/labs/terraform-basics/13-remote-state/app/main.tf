# Lab 13, step 2: a small project whose state moves from your laptop into the bucket.

# UI: SQS. Floci takes about 20 seconds to create a queue: long enough to see the state lock (13.5).
resource "aws_sqs_queue" "jobs" {
  name = "tf-lab13-jobs"
  tags = { Lab = "13-remote-state" }
}

# ---------- Secrets (13.6) ----------

# The usual way: the secret is an argument, so Terraform stores it in the state.
resource "aws_ssm_parameter" "secret_in_state" {
  name  = "/tf-lab13/secret-in-state"
  type  = "SecureString"
  value = "plain-text-in-state-123"
  tags  = { Lab = "13-remote-state" }
}

# An EPHEMERAL resource: its result exists only while Terraform runs and is never saved
# in the state or a plan file. This one asks Secrets Manager for a new random password.
ephemeral "aws_secretsmanager_random_password" "db" {
  password_length     = 24
  exclude_punctuation = true
}

# A WRITE-ONLY argument (value_wo): Terraform sends the value to AWS and forgets it.
# Because it can't compare old and new, it writes again only when value_wo_version changes.
resource "aws_ssm_parameter" "secret_write_only" {
  name             = "/tf-lab13/secret-write-only"
  type             = "SecureString"
  value_wo         = ephemeral.aws_secretsmanager_random_password.db.random_password
  value_wo_version = var.password_version
  tags             = { Lab = "13-remote-state" }
}

variable "password_version" {
  description = "Increase by 1 to store a new random password"
  type        = number
  default     = 1
}
