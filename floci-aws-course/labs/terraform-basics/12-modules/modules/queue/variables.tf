# The module's INPUTS. The caller sets them as arguments of its module block.

variable "name" {
  description = "Name of the main queue. The dead-letter queue gets the same name plus -dlq"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.name))
    error_message = "name may contain only lowercase letters, digits and dashes."
  }
}

variable "retention_days" {
  description = "How many days the main queue keeps a message"
  type        = number
  default     = 4
}

variable "max_receive_count" {
  description = "Failed receives before a message moves to the dead-letter queue"
  type        = number
  default     = 3
}

variable "tags" {
  description = "Tags for both queues"
  type        = map(string)
  default     = {}
}
