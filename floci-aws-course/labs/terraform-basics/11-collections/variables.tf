variable "vpc_cidr" {
  description = "Address range of the lab VPC"
  type        = string
  default     = "10.11.0.0/16"
}

# A map of objects: one entry per subnet. The KEY ("app-a") is the subnet's name; the VALUE has its settings.
variable "subnets" {
  description = "Subnets to create: name => { cidr, az, tier }"
  type = map(object({
    cidr = string
    az   = string
    tier = string
  }))

  validation {
    condition     = alltrue([for s in values(var.subnets) : contains(["public", "app", "db"], s.tier)])
    error_message = "Each subnet's tier must be \"public\", \"app\" or \"db\"."
  }
}

# A list of objects: one entry per port to open.
variable "ingress_rules" {
  description = "Ports the web security group accepts from inside the VPC"
  type = list(object({
    port        = number
    description = string
  }))
}

variable "report_buckets" {
  description = "Buckets the app may read (used to build an IAM policy)"
  type        = list(string)
}

variable "allow_delete" {
  description = "true adds a policy statement that allows deleting objects"
  type        = bool
  default     = false
}

variable "public_access" {
  description = "true creates an internet gateway"
  type        = bool
  default     = false
}
