# Inputs for the network module. The values themselves live in envs/local/terraform.tfvars,
# so the same module could build a second environment with different numbers.

variable "name" {
  description = "Short prefix for every resource name and Name tag, e.g. \"todo\""
  type        = string
}

variable "vpc_cidr" {
  description = "IP range of the whole VPC. Every subnet must fit inside it."
  type        = string
}

variable "subnets" {
  description = <<-EOT
    The subnets to create, keyed by a short name (e.g. "public-a").
    tier = "public" (ALB, NAT gateway), "app" (frontend/backend tasks) or "db" (database).
    az   = the Availability Zone the subnet lives in.
  EOT
  type = map(object({
    cidr = string
    az   = string
    tier = string
  }))

  # Catch typos early: Terraform refuses to plan if a tier is not one of the three we use.
  validation {
    condition     = alltrue([for s in values(var.subnets) : contains(["public", "app", "db"], s.tier)])
    error_message = "Each subnet's tier must be \"public\", \"app\" or \"db\"."
  }
}

variable "nat_subnet" {
  description = "Key of the public subnet that holds the single NAT gateway (one NAT keeps costs low on real AWS)."
  type        = string
}

variable "nacl_db_deny_test" {
  description = "Test switch: true adds a DENY for Postgres from the app subnets to the db NACL."
  type        = bool
  default     = false
}
