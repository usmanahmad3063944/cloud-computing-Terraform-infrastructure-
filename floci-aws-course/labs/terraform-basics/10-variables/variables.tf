# Lab 10: input variables. Every value that may differ between runs or environments is a variable.

# A string with NO default: Terraform needs a value (from terraform.tfvars, -var, ...) or it asks for one.
variable "environment" {
  description = "Which environment this is: dev, test or prod"
  type        = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment must be \"dev\", \"test\" or \"prod\"."
  }
}

# A number with a default and a range check.
variable "retention_days" {
  description = "How many days the queue keeps a message (SQS allows 1 to 14)"
  type        = number
  default     = 4

  validation {
    condition     = var.retention_days >= 1 && var.retention_days <= 14
    error_message = "retention_days must be between 1 and 14."
  }
}

# A bool: a switch.
variable "slow_consumers" {
  description = "true gives consumers 5 minutes per message instead of 30 seconds"
  type        = bool
  default     = false
}

# A list of strings, where every item is checked.
variable "allowed_cidrs" {
  description = "Networks allowed to call the service, in CIDR notation"
  type        = list(string)

  validation {
    # can() turns "this would be an error" into false. cidrnetmask() fails on anything that isn't a CIDR.
    condition     = alltrue([for c in var.allowed_cidrs : can(cidrnetmask(c))])
    error_message = "Every item in allowed_cidrs must be a CIDR block such as 10.0.0.0/16."
  }
}

# A map of strings: any keys, every value a string.
variable "tags" {
  description = "Extra tags for every resource"
  type        = map(string)
  default     = {}
}

# An object: a record with fixed, named fields of their own types.
variable "alerts" {
  description = "Where alerts go, and how many waiting messages trigger one"
  type = object({
    email     = string
    threshold = number
  })
}

# null is allowed and means "not set". The code then picks a fallback with coalesce().
variable "owner" {
  description = "Person responsible for these resources (optional)"
  type        = string
  default     = null
  nullable    = true
}

# A secret: no default, never written in a file. Set it with the TF_VAR_api_key environment variable.
# sensitive = true hides it in plan and apply output (but NOT in the state file: chapter 7.5, chapter 13).
variable "api_key" {
  description = "Key for an external service (fake, for the lab)"
  type        = string
  sensitive   = true
}
